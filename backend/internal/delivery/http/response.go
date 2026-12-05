package httpdelivery

import (
	"errors"
	"net/http"

	"github.com/gin-gonic/gin"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
)

func writeError(c *gin.Context, err error) {
	var de *domain.Error
	if errors.As(err, &de) {
		status := http.StatusBadRequest
		switch {
		case errors.Is(de.Err, domain.ErrUnauthorized), errors.Is(de.Err, domain.ErrInvalidCredentials):
			status = http.StatusUnauthorized
		case errors.Is(de.Err, domain.ErrForbidden):
			status = http.StatusForbidden
		case errors.Is(de.Err, domain.ErrNotFound):
			status = http.StatusNotFound
		case errors.Is(de.Err, domain.ErrConflict):
			status = http.StatusConflict
		case errors.Is(de.Err, domain.ErrValidation):
			status = http.StatusBadRequest
		}
		code := de.Code
		if code == "" {
			code = "error"
		}
		c.JSON(status, gin.H{"error": gin.H{"code": code, "message": de.Message, "details": gin.H{}}})
		return
	}
	c.JSON(http.StatusInternalServerError, gin.H{"error": gin.H{"code": "internal_error", "message": "internal server error", "details": gin.H{}}})
}

func userJSON(u domain.User) gin.H {
	return gin.H{
		"id":           u.ID.String(),
		"email":        u.Email,
		"display_name": u.DisplayName,
		"locale":       u.Locale,
		"theme":        u.Theme,
		"created_at":   u.CreatedAt.UTC().Format(timeRFC3339),
	}
}

const timeRFC3339 = "2006-01-02T15:04:05Z"

func workspaceJSON(ws domain.Workspace) gin.H {
	var renewal any
	if ws.RenewalDay != nil {
		renewal = *ws.RenewalDay
	}
	var active any
	if ws.ActiveMonth != nil {
		active = *ws.ActiveMonth
	}
	spent := ws.SpentAmount
	if spent == "" {
		spent = "0.00"
	}
	var alert any
	if ws.AlertLabel != nil {
		alert = *ws.AlertLabel
	}
	return gin.H{
		"id":               ws.ID.String(),
		"name":             ws.Name,
		"type":             string(ws.Type),
		"renewal_day":      renewal,
		"active_month":     active,
		"alert_label":      alert,
		"budget_amount":    domain.FormatMoney(mustMoney(ws.BudgetAmount)),
		"spent_amount":     domain.FormatMoney(mustMoney(spent)),
		"remaining_budget": domain.RemainingBudget(ws.BudgetAmount, spent),
		"invite_code":      ws.InviteCode,
		"billing_cycle":    ws.BillingCycle,
		"pending_count":    ws.PendingCount,
		"purchased_count":  ws.PurchasedCount,
		"created_at":       ws.CreatedAt.UTC().Format(timeRFC3339),
	}
}

func mustMoney(s string) float64 {
	v, _ := domain.ParseMoney(s)
	return v
}
