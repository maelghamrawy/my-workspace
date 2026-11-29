package ws

import (
	"context"
	"encoding/json"
	"net/http"
	"strings"
	"time"

	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"github.com/gorilla/websocket"

	"github.com/maelghamrawy/my-workspace/backend/internal/pkg/authjwt"
	"github.com/maelghamrawy/my-workspace/backend/internal/usecase"
)

var upgrader = websocket.Upgrader{
	CheckOrigin: func(r *http.Request) bool { return true },
}

type Handler struct {
	hub        *Hub
	jwt        *authjwt.Manager
	workspaces *usecase.WorkspaceUsecase
}

func NewHandler(hub *Hub, jwt *authjwt.Manager, workspaces *usecase.WorkspaceUsecase) *Handler {
	return &Handler{hub: hub, jwt: jwt, workspaces: workspaces}
}

func (h *Handler) Connect(c *gin.Context) {
	token := c.Query("access_token")
	if token == "" {
		header := c.GetHeader("Authorization")
		if strings.HasPrefix(header, "Bearer ") {
			token = strings.TrimSpace(strings.TrimPrefix(header, "Bearer "))
		}
	}
	if token == "" {
		c.JSON(http.StatusUnauthorized, gin.H{"error": gin.H{"code": "unauthorized", "message": "missing access token", "details": gin.H{}}})
		return
	}
	claims, err := h.jwt.Parse(token, authjwt.TokenAccess)
	if err != nil {
		c.JSON(http.StatusUnauthorized, gin.H{"error": gin.H{"code": "unauthorized", "message": "invalid access token", "details": gin.H{}}})
		return
	}

	conn, err := upgrader.Upgrade(c.Writer, c.Request, nil)
	if err != nil {
		return
	}
	client := &Client{
		hub:           h.hub,
		conn:          conn,
		userID:        claims.UserID,
		send:          make(chan []byte, 64),
		subscriptions: make(map[uuid.UUID]struct{}),
	}
	h.hub.Register(client)

	go client.writePump()
	go client.readPump(h)
}

type clientMessage struct {
	Event       string `json:"event"`
	WorkspaceID string `json:"workspace_id"`
}

func (c *Client) readPump(h *Handler) {
	defer func() {
		h.hub.Unregister(c)
		_ = c.conn.Close()
	}()
	_ = c.conn.SetReadDeadline(time.Now().Add(60 * time.Second))
	c.conn.SetPongHandler(func(string) error {
		_ = c.conn.SetReadDeadline(time.Now().Add(60 * time.Second))
		return nil
	})
	for {
		_, data, err := c.conn.ReadMessage()
		if err != nil {
			return
		}
		var msg clientMessage
		if err := json.Unmarshal(data, &msg); err != nil {
			continue
		}
		switch msg.Event {
		case "ping":
			payload, _ := json.Marshal(map[string]any{
				"event":       "pong",
				"occurred_at": time.Now().UTC().Format(time.RFC3339),
				"payload":     map[string]any{},
			})
			select {
			case c.send <- payload:
			default:
			}
		case "subscribe.workspace":
			wsID, err := uuid.Parse(msg.WorkspaceID)
			if err != nil {
				continue
			}
			member, err := h.workspaces.IsMember(context.Background(), wsID, c.userID)
			if err != nil || !member {
				continue
			}
			c.subscribe(wsID)
		case "unsubscribe.workspace":
			wsID, err := uuid.Parse(msg.WorkspaceID)
			if err != nil {
				continue
			}
			c.unsubscribe(wsID)
		}
	}
}

func (c *Client) writePump() {
	ticker := time.NewTicker(30 * time.Second)
	defer func() {
		ticker.Stop()
		_ = c.conn.Close()
	}()
	for {
		select {
		case msg, ok := <-c.send:
			_ = c.conn.SetWriteDeadline(time.Now().Add(10 * time.Second))
			if !ok {
				_ = c.conn.WriteMessage(websocket.CloseMessage, []byte{})
				return
			}
			if err := c.conn.WriteMessage(websocket.TextMessage, msg); err != nil {
				return
			}
		case <-ticker.C:
			_ = c.conn.SetWriteDeadline(time.Now().Add(10 * time.Second))
			if err := c.conn.WriteMessage(websocket.PingMessage, nil); err != nil {
				return
			}
		}
	}
}
