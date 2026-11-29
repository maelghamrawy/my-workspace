package httpdelivery_test

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"runtime"
	"testing"
	"time"

	"github.com/maelghamrawy/my-workspace/backend/internal/config"
	httpdelivery "github.com/maelghamrawy/my-workspace/backend/internal/delivery/http"
	"github.com/maelghamrawy/my-workspace/backend/internal/pkg/authjwt"
	"github.com/maelghamrawy/my-workspace/backend/internal/repository"
	"github.com/maelghamrawy/my-workspace/backend/internal/usecase"
)

func TestAuthAndWorkspacesIntegration(t *testing.T) {
	dbURL := os.Getenv("DATABASE_URL")
	if dbURL == "" {
		dbURL = "postgres://myworkspace:myworkspace@localhost:5432/myworkspace?sslmode=disable"
	}
	ctx := context.Background()
	pool, err := repository.NewPool(ctx, dbURL)
	if err != nil {
		t.Skipf("postgres unavailable: %v", err)
	}
	defer pool.Close()

	_, filename, _, _ := runtime.Caller(0)
	migrations := filepath.Clean(filepath.Join(filepath.Dir(filename), "..", "..", "..", "migrations"))
	if err := repository.ApplyMigrations(ctx, pool, migrations); err != nil {
		t.Fatalf("migrate: %v", err)
	}

	suffix := time.Now().UnixNano()
	cfg := config.Config{
		JWTSecret:       "test-secret",
		AccessTokenTTL:  time.Hour,
		RefreshTokenTTL: 24 * time.Hour,
	}
	jwtMgr := authjwt.NewManager(cfg.JWTSecret, cfg.AccessTokenTTL, cfg.RefreshTokenTTL)
	authUC := usecase.NewAuthUsecase(repository.NewUserRepository(pool), jwtMgr)
	wsUC := usecase.NewWorkspaceUsecase(repository.NewWorkspaceRepository(pool))
	router := httpdelivery.NewRouter(authUC, wsUC, jwtMgr)

	regResp := doJSON(t, router, http.MethodPost, "/v1/auth/register", map[string]any{
		"email":        fmt.Sprintf("owner%d@example.com", suffix),
		"password":     "password123",
		"display_name": "Owner",
		"locale":       "en-US",
		"theme":        "system",
	}, "")
	if regResp.Code != http.StatusCreated {
		t.Fatalf("register status=%d body=%s", regResp.Code, regResp.Body.String())
	}
	var reg struct {
		AccessToken string `json:"access_token"`
	}
	if err := json.Unmarshal(regResp.Body.Bytes(), &reg); err != nil {
		t.Fatal(err)
	}

	createResp := doJSON(t, router, http.MethodPost, "/v1/workspaces", map[string]any{
		"name": "Groceries", "type": "recurring", "renewal_day": 1, "budget_amount": "500.00",
	}, reg.AccessToken)
	if createResp.Code != http.StatusCreated {
		t.Fatalf("create status=%d body=%s", createResp.Code, createResp.Body.String())
	}
	var created struct {
		ID         string `json:"id"`
		InviteCode string `json:"invite_code"`
	}
	if err := json.Unmarshal(createResp.Body.Bytes(), &created); err != nil {
		t.Fatal(err)
	}

	pastMonth := time.Now().UTC().AddDate(0, -2, 0).Format("2006-01")
	oneResp := doJSON(t, router, http.MethodPost, "/v1/workspaces", map[string]any{
		"name": "Old Party", "type": "one_time", "active_month": pastMonth, "budget_amount": "20.00",
	}, reg.AccessToken)
	if oneResp.Code != http.StatusCreated {
		t.Fatalf("one_time create status=%d body=%s", oneResp.Code, oneResp.Body.String())
	}

	homeResp := doJSON(t, router, http.MethodGet, "/v1/workspaces?view=home", nil, reg.AccessToken)
	if homeResp.Code != http.StatusOK {
		t.Fatalf("home status=%d", homeResp.Code)
	}
	var home struct {
		Items []struct {
			Name string `json:"name"`
		} `json:"items"`
	}
	_ = json.Unmarshal(homeResp.Body.Bytes(), &home)
	for _, item := range home.Items {
		if item.Name == "Old Party" {
			t.Fatal("ended one_time workspace must not appear on home")
		}
	}

	reportsResp := doJSON(t, router, http.MethodGet, "/v1/workspaces?view=reports", nil, reg.AccessToken)
	var reports struct {
		Items []struct {
			Name string `json:"name"`
		} `json:"items"`
	}
	_ = json.Unmarshal(reportsResp.Body.Bytes(), &reports)
	foundPast := false
	for _, item := range reports.Items {
		if item.Name == "Old Party" {
			foundPast = true
		}
	}
	if !foundPast {
		t.Fatal("ended one_time workspace must appear in reports")
	}

	joinReg := doJSON(t, router, http.MethodPost, "/v1/auth/register", map[string]any{
		"email": fmt.Sprintf("member%d@example.com", suffix), "password": "password123", "display_name": "Member",
	}, "")
	if joinReg.Code != http.StatusCreated {
		t.Fatalf("member register status=%d", joinReg.Code)
	}
	var joinTok struct {
		AccessToken string `json:"access_token"`
	}
	_ = json.Unmarshal(joinReg.Body.Bytes(), &joinTok)

	joinResp := doJSON(t, router, http.MethodPost, "/v1/workspaces/join", map[string]any{
		"invite_code": created.InviteCode,
	}, joinTok.AccessToken)
	if joinResp.Code != http.StatusOK {
		t.Fatalf("join status=%d body=%s", joinResp.Code, joinResp.Body.String())
	}

	getResp := doJSON(t, router, http.MethodGet, "/v1/workspaces/"+created.ID, nil, joinTok.AccessToken)
	if getResp.Code != http.StatusOK {
		t.Fatalf("member get status=%d body=%s", getResp.Code, getResp.Body.String())
	}
}

func doJSON(t *testing.T, handler http.Handler, method, path string, body any, token string) *httptest.ResponseRecorder {
	t.Helper()
	var buf bytes.Buffer
	if body != nil {
		if err := json.NewEncoder(&buf).Encode(body); err != nil {
			t.Fatal(err)
		}
	}
	req := httptest.NewRequest(method, path, &buf)
	req.Header.Set("Content-Type", "application/json")
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	return rec
}
