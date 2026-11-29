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

func TestParseQuantityRejectsNonFinite(t *testing.T) {
	for _, raw := range []string{"NaN", "Inf", "-Inf", "+Inf", "nan", "inf"} {
		if _, err := domain.ParseQuantity(raw); err == nil {
			t.Fatalf("expected error for quantity %q", raw)
		}
	}
}

func TestParseMoneyRejectsNonFinite(t *testing.T) {
	for _, raw := range []string{"NaN", "Inf", "-Inf", "+Inf", "nan", "inf"} {
		if _, err := domain.ParseMoney(raw); err == nil {
			t.Fatalf("expected error for money %q", raw)
		}
	}
}

func TestValidatePurchaseAmountsRejectsNonFinite(t *testing.T) {
	cases := []struct {
		qty, price string
	}{
		{"NaN", "1.00"},
		{"Inf", "1.00"},
		{"-Inf", "1.00"},
		{"1.000", "NaN"},
		{"1.000", "Inf"},
		{"1.000", "-Inf"},
	}
	for _, tc := range cases {
		if err := domain.ValidatePurchaseAmounts(tc.qty, tc.price); err == nil {
			t.Fatalf("expected error for qty=%q price=%q", tc.qty, tc.price)
		}
	}
}

func TestParseQuantityRejectsOverflow(t *testing.T) {
	if _, err := domain.ParseQuantity("1000000000"); err == nil {
		t.Fatal("expected overflow error for quantity beyond NUMERIC(12,3)")
	}
}

func TestParseMoneyRejectsOverflow(t *testing.T) {
	if _, err := domain.ParseMoney("10000000000"); err == nil {
		t.Fatal("expected overflow error for money beyond NUMERIC(12,2)")
	}
}
