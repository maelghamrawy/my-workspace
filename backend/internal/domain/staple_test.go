package domain_test

import (
	"testing"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
)

func TestRequireRecurringWorkspace(t *testing.T) {
	if err := domain.RequireRecurringWorkspace(domain.WorkspaceRecurring); err != nil {
		t.Fatalf("recurring should allow staples: %v", err)
	}
	if err := domain.RequireRecurringWorkspace(domain.WorkspaceOneTime); err == nil {
		t.Fatal("one_time must reject staples")
	}
}

func TestValidateDefaultQty(t *testing.T) {
	if err := domain.ValidateDefaultQty("1.000"); err != nil {
		t.Fatalf("valid qty: %v", err)
	}
	if err := domain.ValidateDefaultQty("0"); err == nil {
		t.Fatal("expected error for zero qty")
	}
}
