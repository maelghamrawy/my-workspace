package main

import (
	"context"
	"log"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"syscall"
	"time"

	"github.com/maelghamrawy/my-workspace/backend/internal/adapter/firebase"
	"github.com/maelghamrawy/my-workspace/backend/internal/config"
	httpdelivery "github.com/maelghamrawy/my-workspace/backend/internal/delivery/http"
	"github.com/maelghamrawy/my-workspace/backend/internal/delivery/ws"
	"github.com/maelghamrawy/my-workspace/backend/internal/pkg/authjwt"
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

	jwtMgr := authjwt.NewManager(cfg.JWTSecret, cfg.AccessTokenTTL, cfg.RefreshTokenTTL)
	userRepo := repository.NewUserRepository(pool)
	wsRepo := repository.NewWorkspaceRepository(pool)
	stapleRepo := repository.NewStapleRepository(pool)
	orderRepo := repository.NewOrderRepository(pool)

	hub := ws.NewHub()
	notifier := firebase.NewNotifier(ctx)
	notifyUC := usecase.NewNotifyUsecase(wsRepo, notifier)
	authUC := usecase.NewAuthUsecase(userRepo, jwtMgr)
	wsUC := usecase.NewWorkspaceUsecase(wsRepo, hub)
	stapleUC := usecase.NewStapleUsecase(stapleRepo, wsRepo, hub)
	orderUC := usecase.NewOrderUsecase(orderRepo, wsRepo, hub).WithNotify(notifyUC)
	reportUC := usecase.NewReportUsecase(orderRepo)
	wsHandler := ws.NewHandler(hub, jwtMgr, wsUC)

	router := httpdelivery.NewRouter(httpdelivery.Deps{
		Auth: authUC, Workspaces: wsUC, Staples: stapleUC, Orders: orderUC,
		Reports: reportUC, Notify: notifyUC, JWT: jwtMgr, WS: wsHandler,
	})
	srv := &http.Server{Addr: cfg.HTTPAddr, Handler: router}

	go func() {
		log.Printf("listening on %s", cfg.HTTPAddr)
		if err := srv.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Fatalf("http: %v", err)
		}
	}()

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	<-stop

	shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	_ = srv.Shutdown(shutdownCtx)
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
