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
	"github.com/maelghamrawy/my-workspace/backend/internal/delivery/ws"
	"github.com/maelghamrawy/my-workspace/backend/internal/pkg/authjwt"
	"github.com/maelghamrawy/my-workspace/backend/internal/repository"
	"github.com/maelghamrawy/my-workspace/backend/internal/usecase"
)

func TestRegisterWithoutDisplayNameThenPatchMe(t *testing.T) {
	router, cleanup := setupRouter(t)
	defer cleanup()

	suffix := time.Now().UnixNano()
	email := fmt.Sprintf("noname%d@example.com", suffix)
	regResp := doJSON(t, router, http.MethodPost, "/v1/auth/register", map[string]any{
		"email": email, "password": "password123", "locale": "en-US", "theme": "system",
	}, "")
	if regResp.Code != http.StatusCreated {
		t.Fatalf("register without display_name status=%d body=%s", regResp.Code, regResp.Body.String())
	}
	var reg struct {
		AccessToken string `json:"access_token"`
		User        struct {
			DisplayName string `json:"display_name"`
		} `json:"user"`
	}
	if err := json.Unmarshal(regResp.Body.Bytes(), &reg); err != nil {
		t.Fatal(err)
	}
	if reg.User.DisplayName != "" {
		t.Fatalf("expected empty display_name, got %q", reg.User.DisplayName)
	}

	patch := doJSON(t, router, http.MethodPatch, "/v1/me", map[string]any{
		"display_name": "Samira",
	}, reg.AccessToken)
	if patch.Code != http.StatusOK {
		t.Fatalf("PATCH /me status=%d body=%s", patch.Code, patch.Body.String())
	}
	var me struct {
		DisplayName string `json:"display_name"`
	}
	_ = json.Unmarshal(patch.Body.Bytes(), &me)
	if me.DisplayName != "Samira" {
		t.Fatalf("expected Samira, got %q", me.DisplayName)
	}
}

func TestMembershipIDORForbidden(t *testing.T) {
	router, cleanup := setupRouter(t)
	defer cleanup()

	suffix := time.Now().UnixNano()
	ownerToken := register(t, router, fmt.Sprintf("owner%d@example.com", suffix), "Owner")
	strangerToken := register(t, router, fmt.Sprintf("stranger%d@example.com", suffix), "Stranger")

	create := doJSON(t, router, http.MethodPost, "/v1/workspaces", map[string]any{
		"name": "Private", "type": "recurring", "renewal_day": 1, "budget_amount": "10.00",
	}, ownerToken)
	if create.Code != http.StatusCreated {
		t.Fatalf("create: %s", create.Body.String())
	}
	var ws struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(create.Body.Bytes(), &ws)

	paths := []struct {
		method string
		path   string
		body   any
	}{
		{http.MethodGet, "/v1/workspaces/" + ws.ID, nil},
		{http.MethodPatch, "/v1/workspaces/" + ws.ID, map[string]any{"name": "Hijack"}},
		{http.MethodDelete, "/v1/workspaces/" + ws.ID, nil},
		{http.MethodGet, "/v1/workspaces/" + ws.ID + "/orders", nil},
		{http.MethodPost, "/v1/workspaces/" + ws.ID + "/orders", map[string]any{"name": "X"}},
		{http.MethodGet, "/v1/workspaces/" + ws.ID + "/staples", nil},
		{http.MethodPost, "/v1/workspaces/" + ws.ID + "/notify-shopping", map[string]any{}},
	}
	for _, tc := range paths {
		resp := doJSON(t, router, tc.method, tc.path, tc.body, strangerToken)
		if resp.Code != http.StatusForbidden {
			t.Fatalf("%s %s expected 403, got %d body=%s", tc.method, tc.path, resp.Code, resp.Body.String())
		}
	}
}

func TestAuthAndWorkspacesIntegration(t *testing.T) {
	router, cleanup := setupRouter(t)
	defer cleanup()

	suffix := time.Now().UnixNano()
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

func TestOrdersStaplesPurchaseIntegration(t *testing.T) {
	router, cleanup := setupRouter(t)
	defer cleanup()

	suffix := time.Now().UnixNano()
	token := register(t, router, fmt.Sprintf("shopper%d@example.com", suffix), "Shopper")

	recurring := doJSON(t, router, http.MethodPost, "/v1/workspaces", map[string]any{
		"name": "Home", "type": "recurring", "renewal_day": 1, "budget_amount": "100.00",
	}, token)
	if recurring.Code != http.StatusCreated {
		t.Fatalf("recurring create: %s", recurring.Body.String())
	}
	var recWS struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(recurring.Body.Bytes(), &recWS)

	cycle := time.Now().UTC().Format("2006-01")
	oneTimeMonth := cycle
	oneTime := doJSON(t, router, http.MethodPost, "/v1/workspaces", map[string]any{
		"name": "Party", "type": "one_time", "active_month": oneTimeMonth, "budget_amount": "50.00",
	}, token)
	if oneTime.Code != http.StatusCreated {
		t.Fatalf("one_time create: %s", oneTime.Body.String())
	}
	var oneWS struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(oneTime.Body.Bytes(), &oneWS)

	// Staples rejected on one_time
	badStaple := doJSON(t, router, http.MethodPost, "/v1/workspaces/"+oneWS.ID+"/staples", map[string]any{
		"name": "Cake", "default_qty": "1.000",
	}, token)
	if badStaple.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for one_time staple, got %d body=%s", badStaple.Code, badStaple.Body.String())
	}

	stapleResp := doJSON(t, router, http.MethodPost, "/v1/workspaces/"+recWS.ID+"/staples", map[string]any{
		"name": "Milk", "default_qty": "1.000", "notes": nil,
	}, token)
	if stapleResp.Code != http.StatusCreated {
		t.Fatalf("staple create: %s", stapleResp.Body.String())
	}

	orderResp := doJSON(t, router, http.MethodPost, "/v1/workspaces/"+recWS.ID+"/orders", map[string]any{
		"name": "Bread", "billing_cycle": cycle,
	}, token)
	if orderResp.Code != http.StatusCreated {
		t.Fatalf("order create: %s", orderResp.Body.String())
	}
	var order struct {
		ID     string `json:"id"`
		Status string `json:"status"`
	}
	_ = json.Unmarshal(orderResp.Body.Bytes(), &order)
	if order.Status != "pending" {
		t.Fatalf("expected pending, got %s", order.Status)
	}

	pendingResp := doJSON(t, router, http.MethodGet, "/v1/orders/pending?billing_cycle="+cycle, nil, token)
	if pendingResp.Code != http.StatusOK {
		t.Fatalf("pending list: %s", pendingResp.Body.String())
	}
	var pending struct {
		Items []struct {
			ID   string `json:"id"`
			Name string `json:"name"`
		} `json:"items"`
	}
	_ = json.Unmarshal(pendingResp.Body.Bytes(), &pending)
	found := false
	for _, item := range pending.Items {
		if item.ID == order.ID {
			found = true
		}
	}
	if !found {
		t.Fatal("created order must appear in unified pending")
	}

	purchaseResp := doJSON(t, router, http.MethodPost, "/v1/workspaces/"+recWS.ID+"/orders/"+order.ID+"/purchase", map[string]any{
		"quantity": "2.000", "price": "3.50",
	}, token)
	if purchaseResp.Code != http.StatusOK {
		t.Fatalf("purchase: %s", purchaseResp.Body.String())
	}
	var purchased struct {
		Order struct {
			Status   string `json:"status"`
			Quantity string `json:"quantity"`
			Price    string `json:"price"`
		} `json:"order"`
		Workspace struct {
			SpentAmount     string `json:"spent_amount"`
			RemainingBudget string `json:"remaining_budget"`
		} `json:"workspace"`
	}
	_ = json.Unmarshal(purchaseResp.Body.Bytes(), &purchased)
	if purchased.Order.Status != "purchased" || purchased.Order.Quantity != "2.000" || purchased.Order.Price != "3.50" {
		t.Fatalf("unexpected purchase order payload: %+v", purchased.Order)
	}
	if purchased.Workspace.SpentAmount != "7.00" || purchased.Workspace.RemainingBudget != "93.00" {
		t.Fatalf("unexpected budget: spent=%s remaining=%s", purchased.Workspace.SpentAmount, purchased.Workspace.RemainingBudget)
	}

	pendingAfter := doJSON(t, router, http.MethodGet, "/v1/orders/pending?billing_cycle="+cycle, nil, token)
	var pending2 struct {
		Items []struct {
			ID string `json:"id"`
		} `json:"items"`
	}
	_ = json.Unmarshal(pendingAfter.Body.Bytes(), &pending2)
	for _, item := range pending2.Items {
		if item.ID == order.ID {
			t.Fatal("purchased order must leave unified pending")
		}
	}

	wsOrders := doJSON(t, router, http.MethodGet, "/v1/workspaces/"+recWS.ID+"/orders?billing_cycle="+cycle+"&status=purchased", nil, token)
	if wsOrders.Code != http.StatusOK {
		t.Fatalf("workspace purchased list: %s", wsOrders.Body.String())
	}
	var purchasedList struct {
		Items []struct {
			ID string `json:"id"`
		} `json:"items"`
	}
	_ = json.Unmarshal(wsOrders.Body.Bytes(), &purchasedList)
	foundPurchased := false
	for _, item := range purchasedList.Items {
		if item.ID == order.ID {
			foundPurchased = true
		}
	}
	if !foundPurchased {
		t.Fatal("purchased order must appear under workspace purchased list")
	}

	delPurchased := doJSON(t, router, http.MethodDelete, "/v1/workspaces/"+recWS.ID+"/orders/"+order.ID, nil, token)
	if delPurchased.Code != http.StatusConflict {
		t.Fatalf("expected 409 deleting purchased, got %d body=%s", delPurchased.Code, delPurchased.Body.String())
	}

	details := doJSON(t, router, http.MethodGet, "/v1/workspaces/"+recWS.ID, nil, token)
	if details.Code != http.StatusOK {
		t.Fatalf("workspace details: %s", details.Body.String())
	}
	var detail struct {
		SpentAmount     string `json:"spent_amount"`
		RemainingBudget string `json:"remaining_budget"`
		PurchasedCount  int    `json:"purchased_count"`
	}
	_ = json.Unmarshal(details.Body.Bytes(), &detail)
	if detail.SpentAmount != "7.00" || detail.RemainingBudget != "93.00" || detail.PurchasedCount < 1 {
		t.Fatalf("workspace details budget mismatch: %+v", detail)
	}
}

func TestPurchaseRejectsNonFiniteAmounts(t *testing.T) {
	router, cleanup := setupRouter(t)
	defer cleanup()

	suffix := time.Now().UnixNano()
	token := register(t, router, fmt.Sprintf("nanbuyer%d@example.com", suffix), "Buyer")
	wsResp := doJSON(t, router, http.MethodPost, "/v1/workspaces", map[string]any{
		"name": "Finite", "type": "recurring", "renewal_day": 1, "budget_amount": "100.00",
	}, token)
	if wsResp.Code != http.StatusCreated {
		t.Fatalf("workspace create: %s", wsResp.Body.String())
	}
	var ws struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(wsResp.Body.Bytes(), &ws)
	cycle := time.Now().UTC().Format("2006-01")

	cases := []struct {
		name     string
		quantity string
		price    string
	}{
		{"qty NaN", "NaN", "1.00"},
		{"qty Inf", "Inf", "1.00"},
		{"qty -Inf", "-Inf", "1.00"},
		{"price NaN", "1.000", "NaN"},
		{"price Inf", "1.000", "Inf"},
		{"price -Inf", "1.000", "-Inf"},
		{"qty overflow", "1000000000", "1.00"},
		{"price overflow", "1.000", "10000000000"},
	}
	for i, tc := range cases {
		orderResp := doJSON(t, router, http.MethodPost, "/v1/workspaces/"+ws.ID+"/orders", map[string]any{
			"name": fmt.Sprintf("Item-%d", i), "billing_cycle": cycle,
		}, token)
		if orderResp.Code != http.StatusCreated {
			t.Fatalf("%s: order create: %s", tc.name, orderResp.Body.String())
		}
		var order struct {
			ID string `json:"id"`
		}
		_ = json.Unmarshal(orderResp.Body.Bytes(), &order)

		purchaseResp := doJSON(t, router, http.MethodPost, "/v1/workspaces/"+ws.ID+"/orders/"+order.ID+"/purchase", map[string]any{
			"quantity": tc.quantity, "price": tc.price,
		}, token)
		if purchaseResp.Code != http.StatusBadRequest {
			t.Fatalf("%s: expected 400, got %d body=%s", tc.name, purchaseResp.Code, purchaseResp.Body.String())
		}
		var errBody struct {
			Error struct {
				Code    string `json:"code"`
				Message string `json:"message"`
			} `json:"error"`
		}
		_ = json.Unmarshal(purchaseResp.Body.Bytes(), &errBody)
		if errBody.Error.Code != "validation_failed" {
			t.Fatalf("%s: expected validation_failed, got %+v", tc.name, errBody.Error)
		}
	}
}

func TestReportsNotifyAndExportsIntegration(t *testing.T) {
	router, cleanup := setupRouter(t)
	defer cleanup()

	suffix := time.Now().UnixNano()
	ownerToken := register(t, router, fmt.Sprintf("reports%d@example.com", suffix), "Reporter")
	memberToken := register(t, router, fmt.Sprintf("member-rep%d@example.com", suffix), "Member")

	patch := doJSON(t, router, http.MethodPatch, "/v1/me", map[string]any{
		"fcm_token": "token-owner-" + fmt.Sprint(suffix),
	}, ownerToken)
	if patch.Code != http.StatusOK {
		t.Fatalf("patch me: %s", patch.Body.String())
	}
	_ = doJSON(t, router, http.MethodPatch, "/v1/me", map[string]any{
		"fcm_token": "token-member-" + fmt.Sprint(suffix),
	}, memberToken)

	wsResp := doJSON(t, router, http.MethodPost, "/v1/workspaces", map[string]any{
		"name": "Groceries", "type": "recurring", "renewal_day": 1, "budget_amount": "200.00",
		"alert_label": "I'm at the supermarket",
	}, ownerToken)
	if wsResp.Code != http.StatusCreated {
		t.Fatalf("create ws: %s", wsResp.Body.String())
	}
	var ws struct {
		ID         string `json:"id"`
		InviteCode string `json:"invite_code"`
	}
	_ = json.Unmarshal(wsResp.Body.Bytes(), &ws)

	join := doJSON(t, router, http.MethodPost, "/v1/workspaces/join", map[string]any{
		"invite_code": ws.InviteCode,
	}, memberToken)
	if join.Code != http.StatusOK {
		t.Fatalf("join: %s", join.Body.String())
	}

	pastMonth := time.Now().UTC().AddDate(0, -1, 0).Format("2006-01")
	pastWS := doJSON(t, router, http.MethodPost, "/v1/workspaces", map[string]any{
		"name": "Old Trip", "type": "one_time", "active_month": pastMonth, "budget_amount": "80.00",
	}, ownerToken)
	if pastWS.Code != http.StatusCreated {
		t.Fatalf("past one_time: %s", pastWS.Body.String())
	}
	var past struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(pastWS.Body.Bytes(), &past)

	cycle := time.Now().UTC().Format("2006-01")
	orderResp := doJSON(t, router, http.MethodPost, "/v1/workspaces/"+ws.ID+"/orders", map[string]any{
		"name": "Milk", "billing_cycle": cycle,
	}, ownerToken)
	var order struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(orderResp.Body.Bytes(), &order)
	purchase := doJSON(t, router, http.MethodPost, "/v1/workspaces/"+ws.ID+"/orders/"+order.ID+"/purchase", map[string]any{
		"quantity": "2.000", "price": "5.00",
	}, ownerToken)
	if purchase.Code != http.StatusOK {
		t.Fatalf("purchase: %s", purchase.Body.String())
	}

	pastOrder := doJSON(t, router, http.MethodPost, "/v1/workspaces/"+past.ID+"/orders", map[string]any{
		"name": "Snacks", "billing_cycle": pastMonth,
	}, ownerToken)
	var po struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(pastOrder.Body.Bytes(), &po)
	pastPurchase := doJSON(t, router, http.MethodPost, "/v1/workspaces/"+past.ID+"/orders/"+po.ID+"/purchase", map[string]any{
		"quantity": "1.000", "price": "12.00",
	}, ownerToken)
	if pastPurchase.Code != http.StatusOK {
		t.Fatalf("past purchase: %s", pastPurchase.Body.String())
	}

	summary := doJSON(t, router, http.MethodGet, "/v1/reports/summary?from="+pastMonth+"&to="+cycle, nil, ownerToken)
	if summary.Code != http.StatusOK {
		t.Fatalf("summary: %s", summary.Body.String())
	}
	var sumBody struct {
		Workspaces []struct {
			WorkspaceName string `json:"workspace_name"`
			Cycles        []struct {
				BillingCycle string `json:"billing_cycle"`
			} `json:"cycles"`
		} `json:"workspaces"`
	}
	_ = json.Unmarshal(summary.Body.Bytes(), &sumBody)
	foundPast, foundCurrent := false, false
	for _, w := range sumBody.Workspaces {
		if w.WorkspaceName == "Old Trip" {
			foundPast = true
			for _, c := range w.Cycles {
				if c.BillingCycle == pastMonth {
					foundPast = true
				}
			}
		}
		if w.WorkspaceName == "Groceries" {
			for _, c := range w.Cycles {
				if c.BillingCycle == cycle {
					foundCurrent = true
				}
			}
		}
	}
	if !foundPast || !foundCurrent {
		t.Fatalf("summary missing workspaces/cycles: past=%v current=%v body=%s", foundPast, foundCurrent, summary.Body.String())
	}

	cons := doJSON(t, router, http.MethodGet, "/v1/reports/consumption?billing_cycle="+cycle, nil, ownerToken)
	if cons.Code != http.StatusOK {
		t.Fatalf("consumption: %s", cons.Body.String())
	}
	var consBody struct {
		Items []struct {
			Name string `json:"name"`
		} `json:"items"`
	}
	_ = json.Unmarshal(cons.Body.Bytes(), &consBody)
	if len(consBody.Items) == 0 {
		t.Fatal("expected consumption items for current cycle")
	}

	pdf := doJSON(t, router, http.MethodGet, "/v1/reports/export.pdf?from="+pastMonth+"&to="+cycle, nil, ownerToken)
	if pdf.Code != http.StatusOK {
		t.Fatalf("pdf export: %s", pdf.Body.String())
	}
	if !bytes.HasPrefix(pdf.Body.Bytes(), []byte("%PDF")) {
		t.Fatal("expected PDF magic header")
	}

	xlsx := doJSON(t, router, http.MethodGet, "/v1/reports/export.xlsx?from="+pastMonth+"&to="+cycle, nil, ownerToken)
	if xlsx.Code != http.StatusOK {
		t.Fatalf("xlsx export: %s", xlsx.Body.String())
	}
	if len(xlsx.Body.Bytes()) < 100 {
		t.Fatal("expected non-trivial xlsx payload")
	}

	notify := doJSON(t, router, http.MethodPost, "/v1/workspaces/"+ws.ID+"/notify-shopping", map[string]any{}, ownerToken)
	if notify.Code != http.StatusOK {
		t.Fatalf("notify-shopping: %s", notify.Body.String())
	}
}

func setupRouter(t *testing.T) (http.Handler, func()) {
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
	migrations := filepath.Clean(filepath.Join(filepath.Dir(filename), "..", "..", "..", "migrations"))
	if err := repository.ApplyMigrations(ctx, pool, migrations); err != nil {
		pool.Close()
		t.Fatalf("migrate: %v", err)
	}

	cfg := config.Config{
		JWTSecret:       "test-secret",
		AccessTokenTTL:  time.Hour,
		RefreshTokenTTL: 24 * time.Hour,
	}
	jwtMgr := authjwt.NewManager(cfg.JWTSecret, cfg.AccessTokenTTL, cfg.RefreshTokenTTL)
	hub := ws.NewHub()
	wsRepo := repository.NewWorkspaceRepository(pool)
	orderRepo := repository.NewOrderRepository(pool)
	authUC := usecase.NewAuthUsecase(repository.NewUserRepository(pool), jwtMgr)
	wsUC := usecase.NewWorkspaceUsecase(wsRepo, hub)
	stapleUC := usecase.NewStapleUsecase(repository.NewStapleRepository(pool), wsRepo, hub)
	notifyUC := usecase.NewNotifyUsecase(wsRepo, usecase.NoopNotifier{})
	orderUC := usecase.NewOrderUsecase(orderRepo, wsRepo, hub).WithNotify(notifyUC)
	reportUC := usecase.NewReportUsecase(orderRepo)
	wsHandler := ws.NewHandler(hub, jwtMgr, wsUC)
	router := httpdelivery.NewRouter(httpdelivery.Deps{
		Auth: authUC, Workspaces: wsUC, Staples: stapleUC, Orders: orderUC,
		Reports: reportUC, Notify: notifyUC, JWT: jwtMgr, WS: wsHandler,
	})
	return router, func() { pool.Close() }
}

func register(t *testing.T, router http.Handler, email, name string) string {
	t.Helper()
	resp := doJSON(t, router, http.MethodPost, "/v1/auth/register", map[string]any{
		"email": email, "password": "password123", "display_name": name,
	}, "")
	if resp.Code != http.StatusCreated {
		t.Fatalf("register status=%d body=%s", resp.Code, resp.Body.String())
	}
	var out struct {
		AccessToken string `json:"access_token"`
	}
	if err := json.Unmarshal(resp.Body.Bytes(), &out); err != nil {
		t.Fatal(err)
	}
	return out.AccessToken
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
