package ws

import (
	"encoding/json"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
	"github.com/maelghamrawy/my-workspace/backend/internal/usecase"
)

func TestHubBroadcastsToSubscribersOnly(t *testing.T) {
	hub := NewHub()
	wsID := uuid.New()
	otherID := uuid.New()

	sub := &Client{
		hub:           hub,
		userID:        uuid.New(),
		send:          make(chan []byte, 4),
		subscriptions: map[uuid.UUID]struct{}{wsID: {}},
	}
	other := &Client{
		hub:           hub,
		userID:        uuid.New(),
		send:          make(chan []byte, 4),
		subscriptions: map[uuid.UUID]struct{}{otherID: {}},
	}
	hub.Register(sub)
	hub.Register(other)

	order := domain.Order{
		ID: uuid.New(), WorkspaceID: wsID, WorkspaceName: "Home", Name: "Milk",
		Status: domain.OrderPending, BillingCycle: "2026-11", CreatedBy: uuid.New(), CreatedAt: time.Now().UTC(),
	}
	hub.Publish(usecase.RealtimeEvent{
		Event: "order.created", WorkspaceID: wsID, BillingCycle: "2026-11", OccurredAt: time.Now().UTC(), Payload: order,
	})

	select {
	case msg := <-sub.send:
		var envelope struct {
			Event       string `json:"event"`
			WorkspaceID string `json:"workspace_id"`
		}
		if err := json.Unmarshal(msg, &envelope); err != nil {
			t.Fatal(err)
		}
		if envelope.Event != "order.created" || envelope.WorkspaceID != wsID.String() {
			t.Fatalf("unexpected envelope: %+v", envelope)
		}
	case <-time.After(time.Second):
		t.Fatal("subscriber did not receive event")
	}

	select {
	case <-other.send:
		t.Fatal("non-subscriber must not receive workspace event")
	default:
	}
}
