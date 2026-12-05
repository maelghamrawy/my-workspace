package domain_test

import (
	"testing"
	"time"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
)

func TestIsVisibleOnHome(t *testing.T) {
	now := time.Date(2026, 11, 15, 12, 0, 0, 0, time.UTC)
	month := "2026-11"
	past := "2026-10"

	recurring := domain.Workspace{Type: domain.WorkspaceRecurring}
	if !domain.IsVisibleOnHome(recurring, now) {
		t.Fatal("recurring workspace must show on home")
	}

	active := domain.Workspace{Type: domain.WorkspaceOneTime, ActiveMonth: &month}
	if !domain.IsVisibleOnHome(active, now) {
		t.Fatal("current one_time workspace must show on home")
	}

	ended := domain.Workspace{Type: domain.WorkspaceOneTime, ActiveMonth: &past}
	if domain.IsVisibleOnHome(ended, now) {
		t.Fatal("ended one_time workspace must hide on home")
	}
}

func TestValidateWorkspaceCreate(t *testing.T) {
	day := int16(1)
	month := "2026-11"

	if err := domain.ValidateWorkspaceCreate("Groceries", domain.WorkspaceRecurring, &day, nil, "100.00"); err != nil {
		t.Fatalf("valid recurring: %v", err)
	}
	if err := domain.ValidateWorkspaceCreate("Party", domain.WorkspaceOneTime, nil, &month, "50.00"); err != nil {
		t.Fatalf("valid one_time: %v", err)
	}
	if err := domain.ValidateWorkspaceCreate("Bad", domain.WorkspaceRecurring, nil, nil, "10"); err == nil {
		t.Fatal("expected error for missing renewal_day")
	}
	if err := domain.ValidateWorkspaceCreate("Bad", domain.WorkspaceOneTime, &day, &month, "10"); err == nil {
		t.Fatal("expected error for renewal_day on one_time")
	}
}

func TestNormalizeAlertLabel(t *testing.T) {
	got, err := domain.NormalizeAlertLabel("   ")
	if err != nil || got != nil {
		t.Fatalf("blank should clear: got=%v err=%v", got, err)
	}
	got, err = domain.NormalizeAlertLabel("  at the airport  ")
	if err != nil || got == nil || *got != "at the airport" {
		t.Fatalf("trim failed: got=%v err=%v", got, err)
	}
	long := make([]rune, domain.MaxAlertLabelLen+1)
	for i := range long {
		long[i] = 'x'
	}
	if _, err := domain.NormalizeAlertLabel(string(long)); err == nil {
		t.Fatal("expected over-long alert_label error")
	}
}
