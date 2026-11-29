package main

import (
	"context"
	"log"
	"os"
	"os/signal"
	"path/filepath"
	"syscall"
	"time"

	cronadapter "github.com/maelghamrawy/my-workspace/backend/internal/adapter/cron"
	"github.com/maelghamrawy/my-workspace/backend/internal/adapter/firebase"
	"github.com/maelghamrawy/my-workspace/backend/internal/config"
	"github.com/maelghamrawy/my-workspace/backend/internal/delivery/ws"
	"github.com/maelghamrawy/my-workspace/backend/internal/repository"
	"github.com/maelghamrawy/my-workspace/backend/internal/usecase"
)

func main() {
	cfg, err := config.Load()
	if err != nil {
		log.Fatalf("config: %v", err)
	}

	ctx := context.Background()
	pool, err := repository.NewPool(ctx, cfg.DatabaseURL)
	if err != nil {
		log.Fatalf("database: %v", err)
	}
	defer pool.Close()

	migrationsDir := os.Getenv("MIGRATIONS_DIR")
	if migrationsDir == "" {
		migrationsDir = filepath.Join(findBackendRoot(), "migrations")
	}
	if err := repository.ApplyMigrations(ctx, pool, migrationsDir); err != nil {
		log.Fatalf("migrate: %v", err)
	}

	wsRepo := repository.NewWorkspaceRepository(pool)
	stapleRepo := repository.NewStapleRepository(pool)
	orderRepo := repository.NewOrderRepository(pool)
	hub := ws.NewHub()
	notifier := firebase.NewNotifier(ctx)
	renewalUC := usecase.NewRenewalUsecase(wsRepo, stapleRepo, orderRepo, hub, notifier)

	sched := cronadapter.NewScheduler(renewalUC)
	if err := sched.Start(); err != nil {
		log.Fatalf("cron: %v", err)
	}
	log.Printf("worker: renewal cron started (daily 00:05 UTC)")

	if os.Getenv("RUN_RENEWAL_ONCE") == "1" {
		results, err := sched.RunOnce(ctx)
		if err != nil {
			log.Fatalf("renewal once: %v", err)
		}
		log.Printf("renewal once: %d workspace(s)", len(results))
	}

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	<-stop

	stopCtx := sched.Stop()
	select {
	case <-stopCtx.Done():
	case <-time.After(10 * time.Second):
	}
}

func findBackendRoot() string {
	wd, err := os.Getwd()
	if err != nil {
		return "."
	}
	dir := wd
	for i := 0; i < 6; i++ {
		if _, err := os.Stat(filepath.Join(dir, "migrations")); err == nil {
			return dir
		}
		parent := filepath.Dir(dir)
		if parent == dir {
			break
		}
		dir = parent
	}
	return wd
}
