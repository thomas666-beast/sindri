package chat

import (
	"context"
	"encoding/json"
	"log/slog"
	"sync"
	"time"

	"github.com/gorilla/websocket"
)

// WebSocket tuning. Each client has one writer goroutine (writePump) fed by
// a buffered channel, so a slow socket never blocks a broadcast: if its
// buffer is full the client is dropped and will reconnect.
const (
	writeWait      = 10 * time.Second
	pongWait       = 60 * time.Second
	pingPeriod     = (pongWait * 9) / 10
	maxFrameBytes  = 64 << 10 // inbound frame limit
	sendBuffer     = 64       // queued outbound frames per client
	maxSubsPerConn = 200

	// Inbound rate limit (token bucket): sustained rate and burst.
	ratePerSecond = 10.0
	rateBurst     = 30.0
)

type Hub struct {
	mu        sync.RWMutex
	rooms     map[string]map[*Client]struct{}
	userRooms map[string]map[*Client]struct{}
	svc       *Service
}

type Client struct {
	UserID string
	Conn   *websocket.Conn

	send      chan []byte
	done      chan struct{}
	closeOnce sync.Once
	subs      map[string]struct{} // guarded by Hub.mu

	// token bucket, only touched by the read goroutine
	tokens float64
	last   time.Time
}

// NewClient wraps an upgraded connection for Hub.Serve.
func NewClient(userID string, conn *websocket.Conn) *Client {
	return &Client{
		UserID: userID,
		Conn:   conn,
		send:   make(chan []byte, sendBuffer),
		done:   make(chan struct{}),
		subs:   make(map[string]struct{}),
		tokens: rateBurst,
		last:   time.Now(),
	}
}

func (c *Client) close() {
	c.closeOnce.Do(func() {
		close(c.done)
		_ = c.Conn.Close()
	})
}

// enqueue queues a frame without blocking. A full buffer means the peer is
// not reading; drop it rather than stall everyone else.
func (c *Client) enqueue(data []byte) {
	select {
	case <-c.done:
	case c.send <- data:
	default:
		slog.Debug("chat ws slow client dropped", "user", c.UserID)
		c.close()
	}
}

func (c *Client) allow() bool {
	now := time.Now()
	c.tokens += now.Sub(c.last).Seconds() * ratePerSecond
	if c.tokens > rateBurst {
		c.tokens = rateBurst
	}
	c.last = now
	if c.tokens < 1 {
		return false
	}
	c.tokens--
	return true
}

func (c *Client) writePump() {
	ticker := time.NewTicker(pingPeriod)
	defer func() {
		ticker.Stop()
		c.close()
	}()
	for {
		select {
		case <-c.done:
			return
		case data := <-c.send:
			_ = c.Conn.SetWriteDeadline(time.Now().Add(writeWait))
			if err := c.Conn.WriteMessage(websocket.TextMessage, data); err != nil {
				return
			}
		case <-ticker.C:
			_ = c.Conn.SetWriteDeadline(time.Now().Add(writeWait))
			if err := c.Conn.WriteMessage(websocket.PingMessage, nil); err != nil {
				return
			}
		}
	}
}

type inbound struct {
	Type           string `json:"type"`
	ConversationID string `json:"conversation_id"`
	Body           string `json:"body"`
	IsTyping       bool   `json:"is_typing"`
	ClientID       string `json:"client_id"`
}

type outbound struct {
	Type           string      `json:"type"`
	ConversationID string      `json:"conversation_id,omitempty"`
	Message        *Message    `json:"message,omitempty"`
	UserID         string      `json:"user_id,omitempty"`
	IsTyping       *bool       `json:"is_typing,omitempty"`
	ReadAtUnix     int64       `json:"read_at_unix,omitempty"`
	ClientID       string      `json:"client_id,omitempty"`
	Notification   interface{} `json:"notification,omitempty"`
	Error          string      `json:"error,omitempty"`
}

func NewHub(svc *Service) *Hub {
	return &Hub{
		rooms:     make(map[string]map[*Client]struct{}),
		userRooms: make(map[string]map[*Client]struct{}),
		svc:       svc,
	}
}

func (h *Hub) add(c *Client, convID string) bool {
	h.mu.Lock()
	defer h.mu.Unlock()
	if _, ok := c.subs[convID]; !ok && len(c.subs) >= maxSubsPerConn {
		return false
	}
	if h.rooms[convID] == nil {
		h.rooms[convID] = make(map[*Client]struct{})
	}
	h.rooms[convID][c] = struct{}{}
	c.subs[convID] = struct{}{}
	return true
}

func (h *Hub) removeLocked(c *Client, convID string) {
	if h.rooms[convID] != nil {
		delete(h.rooms[convID], c)
		if len(h.rooms[convID]) == 0 {
			delete(h.rooms, convID)
		}
	}
	delete(c.subs, convID)
}

func (h *Hub) remove(c *Client, convID string) {
	h.mu.Lock()
	h.removeLocked(c, convID)
	h.mu.Unlock()
}

func (h *Hub) subscribed(c *Client, convID string) bool {
	h.mu.RLock()
	_, ok := c.subs[convID]
	h.mu.RUnlock()
	return ok
}

func (h *Hub) register(c *Client) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.userRooms[c.UserID] == nil {
		h.userRooms[c.UserID] = make(map[*Client]struct{})
	}
	h.userRooms[c.UserID][c] = struct{}{}
}

func (h *Hub) unregister(c *Client) {
	h.mu.Lock()
	for convID := range c.subs {
		h.removeLocked(c, convID)
	}
	if h.userRooms[c.UserID] != nil {
		delete(h.userRooms[c.UserID], c)
		if len(h.userRooms[c.UserID]) == 0 {
			delete(h.userRooms, c.UserID)
		}
	}
	h.mu.Unlock()
	c.close()
}

// pruneRoom drops subscribers that are no longer members (after /leave or
// /remove), so they stop receiving the room's messages immediately.
func (h *Hub) pruneRoom(ctx context.Context, convID string) {
	h.mu.RLock()
	clients := make([]*Client, 0, len(h.rooms[convID]))
	for c := range h.rooms[convID] {
		clients = append(clients, c)
	}
	h.mu.RUnlock()
	for _, c := range clients {
		if ok, err := h.svc.IsMember(ctx, convID, c.UserID); err == nil && !ok {
			h.remove(c, convID)
			h.send(c, outbound{Type: "unsubscribed", ConversationID: convID})
		}
	}
}

// DisconnectUser closes every socket of a user (e.g. after an admin
// disables the account).
func (h *Hub) DisconnectUser(userID string) {
	h.mu.RLock()
	clients := make([]*Client, 0, len(h.userRooms[userID]))
	for c := range h.userRooms[userID] {
		clients = append(clients, c)
	}
	h.mu.RUnlock()
	for _, c := range clients {
		c.close()
	}
}

func (h *Hub) PushNotification(userID string, payload outbound) {
	data, err := json.Marshal(payload)
	if err != nil {
		return
	}
	h.pushRaw(userID, data)
}

func (h *Hub) pushRaw(userID string, data []byte) {
	h.mu.RLock()
	for c := range h.userRooms[userID] {
		c.enqueue(data) // non-blocking, safe under RLock
	}
	h.mu.RUnlock()
}

func NewOutboundNotification(n interface{}) outbound {
	return outbound{
		Type:         "notification",
		Notification: n,
	}
}

func (h *Hub) broadcastExcept(convID string, sender *Client, payload outbound) {
	data, err := json.Marshal(payload)
	if err != nil {
		return
	}
	h.mu.RLock()
	for c := range h.rooms[convID] {
		if c != sender {
			c.enqueue(data)
		}
	}
	h.mu.RUnlock()
}

func (h *Hub) broadcast(convID string, payload outbound) {
	h.broadcastExcept(convID, nil, payload)
}

// BroadcastMessage sends a message to everyone in the conversation room and
// pushes a live unread event (with the message) to the other members.
// Used by the WS handler and by the HTTP upload handler for attachments.
func (h *Hub) BroadcastMessage(convID string, authorID string, msg *Message) {
	h.broadcast(convID, outbound{
		Type: "message", ConversationID: convID, Message: msg,
	})

	members, err := h.svc.Members(context.Background(), convID)
	if err != nil {
		return
	}
	data, err := json.Marshal(outbound{
		Type: "chat.unread", ConversationID: convID, UserID: authorID, Message: msg,
	})
	if err != nil {
		return
	}
	for _, memberID := range members {
		if memberID != authorID {
			h.pushRaw(memberID, data)
		}
	}
}

func (h *Hub) Serve(ctx context.Context, c *Client) {
	h.register(c)
	defer h.unregister(c)
	go c.writePump()

	c.Conn.SetReadLimit(maxFrameBytes)
	_ = c.Conn.SetReadDeadline(time.Now().Add(pongWait))
	c.Conn.SetPongHandler(func(string) error {
		return c.Conn.SetReadDeadline(time.Now().Add(pongWait))
	})

	for {
		_, raw, err := c.Conn.ReadMessage()
		if err != nil {
			return
		}
		_ = c.Conn.SetReadDeadline(time.Now().Add(pongWait))

		if !c.allow() {
			h.sendError(c, "rate limited", "")
			continue
		}
		var in inbound
		if err := json.Unmarshal(raw, &in); err != nil {
			h.sendError(c, "invalid json", "")
			continue
		}
		if len(in.ClientID) > 64 {
			in.ClientID = in.ClientID[:64]
		}
		h.handle(ctx, c, in)
	}
}

func (h *Hub) handle(ctx context.Context, c *Client, in inbound) {
	if in.Type != "" && in.Type != "ping" && in.ConversationID == "" {
		h.sendError(c, "conversation_id required", in.ClientID)
		return
	}

	switch in.Type {
	case "ping":
		h.send(c, outbound{Type: "pong"})

	case "subscribe":
		isMember, err := h.svc.IsMember(ctx, in.ConversationID, c.UserID)
		if err != nil || !isMember {
			h.sendError(c, "not a member", "")
			return
		}
		if !h.add(c, in.ConversationID) {
			h.sendError(c, "too many subscriptions", "")
			return
		}
		h.send(c, outbound{Type: "subscribed", ConversationID: in.ConversationID})

	case "unsubscribe":
		h.remove(c, in.ConversationID)
		h.send(c, outbound{Type: "ack", ConversationID: in.ConversationID})

	case "message":
		if in.Body == "" {
			h.sendError(c, "conversation_id and body required", in.ClientID)
			return
		}
		msg, err := h.svc.SendMessage(ctx, in.ConversationID, c.UserID, in.Body)
		if err != nil {
			h.sendError(c, err.Error(), in.ClientID)
			return
		}
		msg.ClientID = in.ClientID

		if msg.System {
			// Command replies are private to the sender.
			h.send(c, outbound{Type: "message", ConversationID: in.ConversationID, Message: msg, ClientID: in.ClientID})
			switch msg.Command {
			case "leave", "remove":
				h.pruneRoom(ctx, in.ConversationID)
			}
			return
		}
		h.BroadcastMessage(in.ConversationID, c.UserID, msg)

	case "read":
		readAt, err := h.svc.MarkReadAt(ctx, in.ConversationID, c.UserID)
		if err != nil {
			return
		}
		members, err := h.svc.Members(ctx, in.ConversationID)
		if err != nil {
			return
		}
		// Everyone, including the reader's other devices (clears their badge).
		data, err := json.Marshal(outbound{
			Type: "read", ConversationID: in.ConversationID,
			UserID: c.UserID, ReadAtUnix: readAt,
		})
		if err != nil {
			return
		}
		for _, memberID := range members {
			h.pushRaw(memberID, data)
		}

	case "typing":
		// Subscription was membership-checked; no DB hit per keystroke.
		if !h.subscribed(c, in.ConversationID) {
			h.sendError(c, "not subscribed", "")
			return
		}
		isTyping := in.IsTyping
		h.broadcastExcept(in.ConversationID, c, outbound{
			Type:           "typing",
			ConversationID: in.ConversationID,
			UserID:         c.UserID,
			IsTyping:       &isTyping,
		})

	default:
		h.sendError(c, "unknown type", "")
	}
}

func (h *Hub) send(c *Client, payload outbound) {
	data, err := json.Marshal(payload)
	if err != nil {
		return
	}
	c.enqueue(data)
}

func (h *Hub) sendError(c *Client, msg, clientID string) {
	h.send(c, outbound{Type: "error", Error: msg, ClientID: clientID})
	slog.Debug("chat ws error", "user", c.UserID, "error", msg)
}
