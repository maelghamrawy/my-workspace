package ws

import (
	"encoding/json"
	"sync"
	"time"

	"github.com/google/uuid"
	"github.com/gorilla/websocket"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
	"github.com/maelghamrawy/my-workspace/backend/internal/usecase"
)

type Hub struct {
	mu      sync.RWMutex
	clients map[*Client]struct{}
}

func NewHub() *Hub {
	return &Hub{clients: make(map[*Client]struct{})}
}

type Client struct {
	hub           *Hub
	conn          *websocket.Conn
	userID        uuid.UUID
	send          chan []byte
	mu            sync.Mutex
	subscriptions map[uuid.UUID]struct{}
}

func (h *Hub) Register(c *Client) {
	h.mu.Lock()
	h.clients[c] = struct{}{}
	h.mu.Unlock()
}

func (h *Hub) Unregister(c *Client) {
	h.mu.Lock()
	if _, ok := h.clients[c]; ok {
		delete(h.clients, c)
		close(c.send)
	}
	h.mu.Unlock()
}

func (h *Hub) Publish(ev usecase.RealtimeEvent) {
	payload, err := marshalEvent(ev)
	if err != nil {
		return
	}
	h.mu.RLock()
	defer h.mu.RUnlock()
	for c := range h.clients {
		if c.subscribed(ev.WorkspaceID) {
			select {
			case c.send <- payload:
			default:
			}
		}
	}
}

func (c *Client) subscribed(workspaceID uuid.UUID) bool {
	c.mu.Lock()
	defer c.mu.Unlock()
	_, ok := c.subscriptions[workspaceID]
	return ok
}

func (c *Client) subscribe(workspaceID uuid.UUID) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.subscriptions[workspaceID] = struct{}{}
}

func (c *Client) unsubscribe(workspaceID uuid.UUID) {
	c.mu.Lock()
	defer c.mu.Unlock()
	delete(c.subscriptions, workspaceID)
}

func marshalEvent(ev usecase.RealtimeEvent) ([]byte, error) {
	body := map[string]any{
		"event":        ev.Event,
		"workspace_id": ev.WorkspaceID.String(),
		"occurred_at":  ev.OccurredAt.UTC().Format(time.RFC3339),
		"payload":      serializePayload(ev.Payload),
	}
	if ev.BillingCycle != "" {
		body["billing_cycle"] = ev.BillingCycle
	}
	return json.Marshal(body)
}

func serializePayload(payload any) any {
	switch v := payload.(type) {
	case domain.Order:
		return orderPayload(v)
	case domain.Staple:
		return staplePayload(v)
	case domain.Workspace:
		return workspacePayload(v)
	case map[string]any:
		out := make(map[string]any, len(v))
		for k, val := range v {
			out[k] = serializePayload(val)
		}
		return out
	default:
		return payload
	}
}

func orderPayload(o domain.Order) map[string]any {
	var stapleID any
	if o.StapleID != nil {
		stapleID = o.StapleID.String()
	}
	var qty any
	if o.Quantity != nil {
		qty = *o.Quantity
	}
	var price any
	if o.Price != nil {
		price = *o.Price
	}
	var purchasedBy any
	if o.PurchasedBy != nil {
		purchasedBy = o.PurchasedBy.String()
	}
	var purchasedAt any
	if o.PurchasedAt != nil {
		purchasedAt = o.PurchasedAt.UTC().Format(time.RFC3339)
	}
	return map[string]any{
		"id":             o.ID.String(),
		"workspace_id":   o.WorkspaceID.String(),
		"workspace_name": o.WorkspaceName,
		"staple_id":      stapleID,
		"name":           o.Name,
		"status":         string(o.Status),
		"billing_cycle":  o.BillingCycle,
		"quantity":       qty,
		"price":          price,
		"created_by":     o.CreatedBy.String(),
		"purchased_by":   purchasedBy,
		"purchased_at":   purchasedAt,
		"created_at":     o.CreatedAt.UTC().Format(time.RFC3339),
	}
}

func staplePayload(s domain.Staple) map[string]any {
	var notes any
	if s.Notes != nil {
		notes = *s.Notes
	}
	return map[string]any{
		"id":           s.ID.String(),
		"workspace_id": s.WorkspaceID.String(),
		"name":         s.Name,
		"default_qty":  s.DefaultQty,
		"notes":        notes,
		"created_at":   s.CreatedAt.UTC().Format(time.RFC3339),
	}
}

func workspacePayload(ws domain.Workspace) map[string]any {
	spent := ws.SpentAmount
	if spent == "" {
		spent = "0.00"
	}
	var renewalDay any
	if ws.RenewalDay != nil {
		renewalDay = *ws.RenewalDay
	}
	var activeMonth any
	if ws.ActiveMonth != nil {
		activeMonth = *ws.ActiveMonth
	}
	var alertLabel any
	if ws.AlertLabel != nil {
		alertLabel = *ws.AlertLabel
	}
	return map[string]any{
		"id":               ws.ID.String(),
		"name":             ws.Name,
		"type":             string(ws.Type),
		"renewal_day":      renewalDay,
		"active_month":     activeMonth,
		"alert_label":      alertLabel,
		"budget_amount":    domain.FormatMoney(mustMoney(ws.BudgetAmount)),
		"spent_amount":     domain.FormatMoney(mustMoney(spent)),
		"remaining_budget": domain.RemainingBudget(ws.BudgetAmount, spent),
		"invite_code":      ws.InviteCode,
		"billing_cycle":    ws.BillingCycle,
		"pending_count":    ws.PendingCount,
		"purchased_count":  ws.PurchasedCount,
	}
}

func mustMoney(s string) float64 {
	v, _ := domain.ParseMoney(s)
	return v
}
