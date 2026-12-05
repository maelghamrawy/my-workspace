package usecase_test

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/maelghamrawy/my-workspace/backend/internal/adapter/firebase"
	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
	"github.com/maelghamrawy/my-workspace/backend/internal/repository"
	"github.com/maelghamrawy/my-workspace/backend/internal/usecase"
)

func TestRenewalIdempotentAndShortMonth(t *testing.T) {
	pool, cleanup := setupUsecasePool(t)
	defer cleanup()
	ctx := context.Background()

	wsRepo := repository.NewWorkspaceRepository(pool)
	stapleRepo := repository.NewStapleRepository(pool)
	orderRepo := repository.NewOrderRepository(pool)
	userRepo := repository.NewUserRepository(pool)

	suffix := time.Now().UnixNano()
	user, err := userRepo.Create(ctx, fmt.Sprintf("renew%d@example.com", suffix), "$2a$10$abcdefghijklmnopqrstuu", "Owner", "en-US", "system")
	if err != nil {
		t.Fatal(err)
	}
	token := "test-fcm-token"
	if _, err := userRepo.Update(ctx, user.ID, repository.UpdateUserInput{FCMToken: &token}); err != nil {
		t.Fatal(err)
	}
	day := int16(31)
	ws, err := wsRepo.Create(ctx, "Monthly", domain.WorkspaceRecurring, &day, nil, "100.00", nil, user.ID)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := stapleRepo.Create(ctx, ws.ID, user.ID, "Milk", "1.000", nil); err != nil {
		t.Fatal(err)
	}
	if _, err := stapleRepo.Create(ctx, ws.ID, user.ID, "Bread", "1.000", nil); err != nil {
		t.Fatal(err)
	}
	// Regular (non-staple) order in a prior cycle — must not be copied by renewal.
	if _, err := orderRepo.Create(ctx, ws.ID, user.ID, "One-off snack", "2026-03", nil); err != nil {
		t.Fatal(err)
	}

	rec := &firebase.RecordingNotifier{}
	fixed := time.Date(2026, 4, 30, 8, 0, 0, 0, time.UTC)
	uc := usecase.NewRenewalUsecase(wsRepo, stapleRepo, orderRepo, nil, rec).WithClock(func() time.Time { return fixed })

	res1, err := uc.RunDaily(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if len(res1) != 1 || len(res1[0].CreatedOrderIDs) != 2 {
		t.Fatalf("first renewal: %+v", res1)
	}
	if res1[0].BillingCycle != "2026-04" {
		t.Fatalf("billing cycle=%s", res1[0].BillingCycle)
	}

	res2, err := uc.RunDaily(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if len(res2) != 0 {
		t.Fatalf("second renewal must be idempotent, got %+v", res2)
	}

	pending, err := orderRepo.ListByWorkspace(ctx, ws.ID, "2026-04", statusPtr(domain.OrderPending))
	if err != nil {
		t.Fatal(err)
	}
	staplePending := 0
	for _, o := range pending {
		if o.StapleID != nil {
			staplePending++
		}
		if o.Name == "One-off snack" {
			t.Fatal("regular orders must not carry into the renewed cycle")
		}
	}
	if staplePending != 2 {
		t.Fatalf("expected 2 staple pending orders, got %d (total pending=%d)", staplePending, len(pending))
	}
	if len(rec.Sent) == 0 {
		t.Fatal("expected FCM notify on renewal with created orders")
	}
}

func statusPtr(s domain.OrderStatus) *domain.OrderStatus { return &s }

func setupUsecasePool(t *testing.T) (*pgxpool.Pool, func()) {
	t.Helper()
	dbURL := os.Getenv("DATABASE_URL")
	if dbURL == "" {
		dbURL = "postgres://myworkspace:myworkspace@localhost:5433/myworkspace?sslmode=disable"
	}
	ctx := context.Background()
	pool, err := repository.NewPool(ctx, dbURL)
	if err != nil {
		t.Skipf("postgres unavailable: %v", err)
	}
	_, filename, _, _ := runtime.Caller(0)
	migrations := filepath.Clean(filepath.Join(filepath.Dir(filename), "..", "..", "migrations"))
	if err := repository.ApplyMigrations(ctx, pool, migrations); err != nil {
		pool.Close()
		t.Fatalf("migrate: %v", err)
	}
	return pool, func() { pool.Close() }
}
