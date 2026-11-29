package usecase

import (
	"time"

	"github.com/google/uuid"
)

type RealtimeEvent struct {
	Event        string
	WorkspaceID  uuid.UUID
	BillingCycle string
	OccurredAt   time.Time
	Payload      any
}

type RealtimePublisher interface {
	Publish(ev RealtimeEvent)
}

type noopPublisher struct{}

func (noopPublisher) Publish(RealtimeEvent) {}
