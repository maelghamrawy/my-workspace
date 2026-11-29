package authjwt_test

import (
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/maelghamrawy/my-workspace/backend/internal/pkg/authjwt"
)

func TestIssueAndParsePair(t *testing.T) {
	mgr := authjwt.NewManager("test-secret-key", time.Hour, 24*time.Hour)
	userID := uuid.New()
	access, refresh, expiresIn, err := mgr.IssuePair(userID, time.Now().UTC())
	if err != nil {
		t.Fatalf("issue: %v", err)
	}
	if expiresIn != 3600 {
		t.Fatalf("expires_in=%d", expiresIn)
	}
	claims, err := mgr.Parse(access, authjwt.TokenAccess)
	if err != nil {
		t.Fatalf("parse access: %v", err)
	}
	if claims.UserID != userID {
		t.Fatalf("user id mismatch")
	}
	if _, err := mgr.Parse(refresh, authjwt.TokenAccess); err == nil {
		t.Fatal("refresh must not parse as access")
	}
	if _, err := mgr.Parse(refresh, authjwt.TokenRefresh); err != nil {
		t.Fatalf("parse refresh: %v", err)
	}
}
