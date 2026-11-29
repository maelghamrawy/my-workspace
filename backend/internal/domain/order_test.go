package domain_test

import (
	"testing"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
)

func TestValidateBillingCycle(t *testing.T) {
	if err := domain.ValidateBillingCycle("2026-11"); err != nil {
		t.Fatalf("valid cycle: %v", err)
	}
	if err := domain.ValidateBillingCycle("2026-13"); err == nil {
		t.Fatal("expected invalid month")
	}
}

func TestPurchaseLineTotal(t *testing.T) {
	total, err := domain.PurchaseLineTotal("2.000", "12.50")
	if err != nil {
		t.Fatal(err)
	}
	if total != "25.00" {
		t.Fatalf("got %s want 25.00", total)
	}
	if _, err := domain.PurchaseLineTotal("0", "1.00"); err == nil {
		t.Fatal("expected zero quantity error")
	}
}
