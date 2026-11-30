package domain_test

import (
	"strings"
	"testing"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
)

func TestValidateDisplayNameOptional(t *testing.T) {
	if err := domain.ValidateDisplayNameOptional(""); err != nil {
		t.Fatalf("empty should be allowed: %v", err)
	}
	if err := domain.ValidateDisplayNameOptional("   "); err != nil {
		t.Fatalf("whitespace-only should be allowed: %v", err)
	}
	if err := domain.ValidateDisplayNameOptional("Sam"); err != nil {
		t.Fatalf("valid name: %v", err)
	}
	long := strings.Repeat("a", 81)
	if err := domain.ValidateDisplayNameOptional(long); err == nil {
		t.Fatal("expected error for >80 chars")
	}
}

func TestValidateDisplayNameRequired(t *testing.T) {
	if err := domain.ValidateDisplayName(""); err == nil {
		t.Fatal("PATCH path must reject empty display_name")
	}
	if err := domain.ValidateDisplayName("Sam"); err != nil {
		t.Fatalf("valid name: %v", err)
	}
}
