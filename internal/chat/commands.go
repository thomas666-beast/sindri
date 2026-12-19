package chat

import (
	"context"
	"errors"
	"fmt"
	"path/filepath"
	"strings"
	"time"
	"unicode"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/thomas666-beast/sindri/internal/db/dbgen"
)

// runCommand handles IRC-style commands. handled=false means the text is not
// a known command and should be sent as a normal message.
//
// Rules:
//   - /clear          any conversation; only hides history for the caller.
//   - /leave          groups only (leaving a DM would orphan it).
//   - /invite @user   groups only; any member may invite.
//   - /remove @user   groups only; only the group creator may remove.
func (s *Service) runCommand(ctx context.Context, convID, authorID, body string) (*Message, bool, error) {
	parts := strings.Fields(body)
	cmd := strings.ToLower(parts[0])

	switch cmd {
	case "/clear", "/leave", "/invite", "/remove":
	default:
		return nil, false, nil
	}

	conv, err := s.q.GetConversation(ctx, convID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, true, ErrNotFound
		}
		return nil, true, fmt.Errorf("get conversation: %w", err)
	}
	isGroup := conv.Kind == "group"

	sys := func(command, text string) *Message {
		return &Message{
			ID: "sys-" + uuid.NewString(), ConversationID: convID, AuthorID: authorID,
			Body: text, CreatedAtUnix: time.Now().Unix(), System: true, Command: command,
		}
	}

	switch cmd {
	case "/clear":
		if err := s.q.ClearChatForUser(ctx, dbgen.ClearChatForUserParams{
			ConversationID: convID, UserID: authorID,
		}); err != nil {
			return nil, true, fmt.Errorf("clear: %w", err)
		}
		return sys("clear", "Chat cleared."), true, nil

	case "/leave":
		if !isGroup {
			return nil, true, fmt.Errorf("/leave only works in groups")
		}
		if err := s.q.RemoveMember(ctx, dbgen.RemoveMemberParams{
			ConversationID: convID, UserID: authorID,
		}); err != nil {
			return nil, true, fmt.Errorf("leave: %w", err)
		}
		s.invalidateMembers(convID)
		return sys("leave", "You left the group."), true, nil

	case "/invite", "/remove":
		if !isGroup {
			return nil, true, fmt.Errorf("%s only works in groups", cmd)
		}
		if len(parts) < 2 {
			return nil, true, fmt.Errorf("usage: %s @username", cmd)
		}
		target := strings.ToLower(strings.TrimPrefix(parts[1], "@"))
		targetID, err := s.ResolveUserID(ctx, target)
		if err != nil {
			return nil, true, fmt.Errorf("user not found: %s", target)
		}
		isMember, err := s.isMember(ctx, convID, targetID)
		if err != nil {
			return nil, true, err
		}

		if cmd == "/invite" {
			if isMember {
				return nil, true, fmt.Errorf("%s is already in the group", target)
			}
			if err := s.q.AddMember(ctx, dbgen.AddMemberParams{
				ConversationID: convID, UserID: targetID,
			}); err != nil {
				return nil, true, fmt.Errorf("invite: %w", err)
			}
			s.invalidateMembers(convID)
			return sys("invite", fmt.Sprintf("Invited @%s to the group.", target)), true, nil
		}

		if conv.CreatedBy != authorID {
			return nil, true, fmt.Errorf("only the group creator can remove members")
		}
		if targetID == authorID {
			return nil, true, fmt.Errorf("use /leave to leave the group")
		}
		if !isMember {
			return nil, true, fmt.Errorf("%s is not in the group", target)
		}
		if err := s.q.RemoveMember(ctx, dbgen.RemoveMemberParams{
			ConversationID: convID, UserID: targetID,
		}); err != nil {
			return nil, true, fmt.Errorf("remove: %w", err)
		}
		s.invalidateMembers(convID)
		return sys("remove", fmt.Sprintf("Removed @%s from the group.", target)), true, nil
	}
	return nil, false, nil
}

// sanitizeFilename keeps the base name, strips control characters and
// quotes, and caps the length. The result is safe for Content-Disposition.
func sanitizeFilename(name string) string {
	name = filepath.Base(strings.ReplaceAll(name, "\\", "/"))
	name = strings.Map(func(r rune) rune {
		if unicode.IsControl(r) || r == '"' || r == '/' {
			return -1
		}
		return r
	}, name)
	name = strings.TrimSpace(name)
	if name == "" || name == "." || name == ".." {
		name = "file"
	}
	if len(name) > 200 {
		ext := filepath.Ext(name)
		if len(ext) > 20 {
			ext = ""
		}
		name = name[:200-len(ext)] + ext
	}
	return name
}
