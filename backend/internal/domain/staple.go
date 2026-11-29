package domain

import (
	"strings"
	"time"

	"github.com/google/uuid"
)

type Staple struct {
	ID          uuid.UUID
	WorkspaceID uuid.UUID
	Name        string
	DefaultQty  string
	Notes       *string
	CreatedBy   uuid.UUID
	CreatedAt   time.Time
	UpdatedAt   time.Time
}

func ValidateStapleName(name string) error {
	n := strings.TrimSpace(name)
	if len(n) < 1 || len(n) > 160 {
		return Wrap(ErrValidation, "validation_failed", "name must be 1-160 characters")
	}
	return nil
}

func ValidateDefaultQty(qty string) error {
	v, err := ParseQuantity(qty)
	if err != nil {
		return err
	}
	if v <= 0 {
		return Wrap(ErrValidation, "validation_failed", "default_qty must be > 0")
	}
	return nil
}

func RequireRecurringWorkspace(typ WorkspaceType) error {
	if typ != WorkspaceRecurring {
		return Wrap(ErrValidation, "validation_failed", "staples are allowed only on recurring workspaces")
	}
	return nil
}
