-- name: CreateConversation :one
INSERT INTO chat_conversations (kind, title, dm_key, created_by)
VALUES ($1, $2, $3, $4)
RETURNING id, kind, title, dm_key, created_by, created_at, updated_at;

-- name: GetConversation :one
SELECT id, kind, title, dm_key, created_by, created_at, updated_at
FROM chat_conversations WHERE id = $1;

-- name: GetConversationByDMKey :one
SELECT id, kind, title, dm_key, created_by, created_at, updated_at
FROM chat_conversations WHERE dm_key = $1;

-- name: AddMember :exec
INSERT INTO chat_members (conversation_id, user_id)
VALUES ($1, $2)
ON CONFLICT DO NOTHING;

-- name: IsMember :one
SELECT EXISTS (
    SELECT 1 FROM chat_members WHERE conversation_id = $1 AND user_id = $2
) AS is_member;

-- name: ListMembers :many
SELECT user_id FROM chat_members WHERE conversation_id = $1;

-- name: GetConversationMembersWithUsername :many
SELECT u.id, u.username
FROM chat_members m
JOIN users u ON u.id = m.user_id
WHERE m.conversation_id = $1
ORDER BY m.joined_at ASC;

-- name: InsertMessage :one
INSERT INTO chat_messages (conversation_id, author_id, ciphertext, nonce)
VALUES ($1, $2, $3, $4)
RETURNING id, conversation_id, author_id, ciphertext, nonce, created_at;

-- name: ListMessages :many
SELECT 
    m.id, 
    m.conversation_id, 
    m.author_id, 
    m.ciphertext, 
    m.nonce, 
    m.created_at,
    a.id AS attachment_id,
    a.filename AS attachment_filename,
    a.content_type AS attachment_content_type,
    a.size_bytes AS attachment_size_bytes
FROM chat_messages m
JOIN chat_members cm ON cm.conversation_id = m.conversation_id AND cm.user_id = sqlc.arg('user_id')::uuid
LEFT JOIN chat_attachments a ON a.message_id = m.id
WHERE m.conversation_id = sqlc.arg('conversation_id')::uuid
  AND (cm.cleared_at IS NULL OR m.created_at > cm.cleared_at)
  AND (sqlc.narg('before_ts')::timestamptz IS NULL
       OR m.created_at < sqlc.narg('before_ts')::timestamptz
       OR (m.created_at = sqlc.narg('before_ts')::timestamptz
           AND m.id < sqlc.narg('before_id')::uuid))
ORDER BY m.created_at DESC, m.id DESC
LIMIT sqlc.arg('lim');

-- name: TouchConversation :exec
UPDATE chat_conversations SET updated_at = now() WHERE id = $1;

-- name: MarkConversationRead :exec
UPDATE chat_members
SET last_read_at = now()
WHERE conversation_id = $1 AND user_id = $2;

-- name: ListMembersWithReadState :many
SELECT
    u.id,
    u.username,
    m.last_read_at
FROM chat_members m
JOIN users u ON u.id = m.user_id
WHERE m.conversation_id = $1
ORDER BY m.joined_at ASC;

-- name: CountUnreadMessages :one
SELECT count(*)::bigint
FROM chat_messages m
JOIN chat_members cm ON cm.conversation_id = m.conversation_id
WHERE cm.user_id = $1
  AND m.author_id <> $1
  AND (cm.last_read_at IS NULL OR m.created_at > cm.last_read_at);

-- name: ClearChatForUser :exec
UPDATE chat_members
SET cleared_at = now()
WHERE conversation_id = $1 AND user_id = $2;

-- name: RemoveMember :exec
DELETE FROM chat_members
WHERE conversation_id = $1 AND user_id = $2;

-- name: CreateChatAttachment :one
INSERT INTO chat_attachments (message_id, filename, content_type, size_bytes, file_path, nonce)
VALUES ($1, $2, $3, $4, $5, $6)
RETURNING id, message_id, filename, content_type, size_bytes, created_at;

-- name: GetChatAttachment :one
SELECT id, message_id, filename, content_type, size_bytes, file_path, nonce, created_at
FROM chat_attachments WHERE id = $1;

-- name: ListAttachmentsByMessage :many
SELECT id, message_id, filename, content_type, size_bytes, created_at
FROM chat_attachments WHERE message_id = ANY(sqlc.arg('message_ids')::uuid[]);

-- name: GetMessage :one
SELECT id, conversation_id, author_id, ciphertext, nonce, created_at
FROM chat_messages WHERE id = $1;

-- name: GetAttachmentByMessage :one
SELECT id FROM chat_attachments WHERE message_id = $1;

-- name: ListMyConversations :many
-- One row per conversation the user belongs to. LATERAL subqueries replace
-- the previous 5 correlated subqueries; each one is a single index probe on
-- chat_messages_conv_idx (conversation_id, created_at DESC, id DESC).
-- Messages before the member's cleared_at are ignored (same rule as
-- ListMessages).
SELECT
    c.id,
    c.kind,
    c.title,
    c.created_at,
    c.updated_at,
    mc.member_count,
    lm.ciphertext AS last_ciphertext,
    lm.nonce      AS last_nonce,
    COALESCE(la.id::text, '')::text AS last_attachment_id,
    uc.unread_count
FROM chat_members me
JOIN chat_conversations c ON c.id = me.conversation_id
CROSS JOIN LATERAL (
    SELECT count(*)::bigint AS member_count
    FROM chat_members x WHERE x.conversation_id = c.id
) mc
LEFT JOIN LATERAL (
    SELECT m.id, m.ciphertext, m.nonce
    FROM chat_messages m
    WHERE m.conversation_id = c.id
      AND (me.cleared_at IS NULL OR m.created_at > me.cleared_at)
    ORDER BY m.created_at DESC, m.id DESC
    LIMIT 1
) lm ON TRUE
LEFT JOIN LATERAL (
    SELECT a.id FROM chat_attachments a WHERE a.message_id = lm.id LIMIT 1
) la ON TRUE
CROSS JOIN LATERAL (
    SELECT count(*)::bigint AS unread_count
    FROM chat_messages m
    WHERE m.conversation_id = c.id
      AND m.author_id <> me.user_id
      AND m.created_at > COALESCE(me.last_read_at, '-infinity'::timestamptz)
      AND (me.cleared_at IS NULL OR m.created_at > me.cleared_at)
) uc
WHERE me.user_id = sqlc.arg('user_id')::uuid
ORDER BY c.updated_at DESC, c.id DESC
LIMIT sqlc.arg('limit') OFFSET sqlc.arg('offset');

-- name: ListMembersForConversations :many
-- Batched member lookup for ListMyConversations (replaces one query per row).
SELECT
    m.conversation_id,
    u.id,
    u.username,
    m.last_read_at
FROM chat_members m
JOIN users u ON u.id = m.user_id
WHERE m.conversation_id = ANY(sqlc.arg('conversation_ids')::uuid[])
ORDER BY m.conversation_id, m.joined_at ASC;

-- name: MarkConversationReadReturning :one
UPDATE chat_members
SET last_read_at = now()
WHERE conversation_id = $1 AND user_id = $2
RETURNING last_read_at;

-- name: InsertMessageAndTouch :one
-- Insert a message and bump the conversation's updated_at in one round trip.
WITH ins AS (
    INSERT INTO chat_messages (conversation_id, author_id, ciphertext, nonce)
    VALUES ($1, $2, $3, $4)
    RETURNING id, conversation_id, author_id, created_at
), touch AS (
    UPDATE chat_conversations SET updated_at = now()
    WHERE id = (SELECT conversation_id FROM ins)
)
SELECT id, conversation_id, author_id, created_at FROM ins;
