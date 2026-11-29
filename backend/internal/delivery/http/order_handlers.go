package httpdelivery

import (
	"net/http"

	"github.com/gin-gonic/gin"
	"github.com/google/uuid"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
	"github.com/maelghamrawy/my-workspace/backend/internal/usecase"
)

type OrderHandlers struct {
	orders *usecase.OrderUsecase
}

func NewOrderHandlers(orders *usecase.OrderUsecase) *OrderHandlers {
	return &OrderHandlers{orders: orders}
}

func (h *OrderHandlers) List(c *gin.Context) {
	userID, ok := currentUserID(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": gin.H{"code": "unauthorized", "message": "unauthorized", "details": gin.H{}}})
		return
	}
	wsID, err := uuid.Parse(c.Param("workspace_id"))
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid workspace_id", "details": gin.H{}}})
		return
	}
	items, cycle, err := h.orders.List(c.Request.Context(), userID, wsID, c.Query("billing_cycle"), c.Query("status"))
	if err != nil {
		writeError(c, err)
		return
	}
	out := make([]gin.H, 0, len(items))
	for _, o := range items {
		out = append(out, orderJSON(o))
	}
	c.JSON(http.StatusOK, gin.H{"billing_cycle": cycle, "items": out})
}

func (h *OrderHandlers) ListPending(c *gin.Context) {
	userID, ok := currentUserID(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": gin.H{"code": "unauthorized", "message": "unauthorized", "details": gin.H{}}})
		return
	}
	items, err := h.orders.ListPending(c.Request.Context(), userID, c.Query("billing_cycle"))
	if err != nil {
		writeError(c, err)
		return
	}
	out := make([]gin.H, 0, len(items))
	for _, o := range items {
		out = append(out, orderJSON(o))
	}
	c.JSON(http.StatusOK, gin.H{"items": out})
}

func (h *OrderHandlers) Create(c *gin.Context) {
	userID, ok := currentUserID(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": gin.H{"code": "unauthorized", "message": "unauthorized", "details": gin.H{}}})
		return
	}
	wsID, err := uuid.Parse(c.Param("workspace_id"))
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid workspace_id", "details": gin.H{}}})
		return
	}
	var req struct {
		Name         string `json:"name"`
		BillingCycle string `json:"billing_cycle"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid json body", "details": gin.H{}}})
		return
	}
	o, err := h.orders.Create(c.Request.Context(), userID, wsID, usecase.CreateOrderInput{
		Name: req.Name, BillingCycle: req.BillingCycle,
	})
	if err != nil {
		writeError(c, err)
		return
	}
	c.JSON(http.StatusCreated, orderJSON(o))
}

func (h *OrderHandlers) Update(c *gin.Context) {
	userID, ok := currentUserID(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": gin.H{"code": "unauthorized", "message": "unauthorized", "details": gin.H{}}})
		return
	}
	wsID, err := uuid.Parse(c.Param("workspace_id"))
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid workspace_id", "details": gin.H{}}})
		return
	}
	orderID, err := uuid.Parse(c.Param("order_id"))
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid order_id", "details": gin.H{}}})
		return
	}
	var req struct {
		Name string `json:"name"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid json body", "details": gin.H{}}})
		return
	}
	o, err := h.orders.Update(c.Request.Context(), userID, wsID, orderID, req.Name)
	if err != nil {
		writeError(c, err)
		return
	}
	c.JSON(http.StatusOK, orderJSON(o))
}

func (h *OrderHandlers) Purchase(c *gin.Context) {
	userID, ok := currentUserID(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": gin.H{"code": "unauthorized", "message": "unauthorized", "details": gin.H{}}})
		return
	}
	wsID, err := uuid.Parse(c.Param("workspace_id"))
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid workspace_id", "details": gin.H{}}})
		return
	}
	orderID, err := uuid.Parse(c.Param("order_id"))
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid order_id", "details": gin.H{}}})
		return
	}
	var req struct {
		Quantity string `json:"quantity"`
		Price    string `json:"price"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid json body", "details": gin.H{}}})
		return
	}
	res, err := h.orders.Purchase(c.Request.Context(), userID, wsID, orderID, usecase.PurchaseInput{
		Quantity: req.Quantity, Price: req.Price,
	})
	if err != nil {
		writeError(c, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{
		"order": orderJSON(res.Order),
		"workspace": gin.H{
			"id":               res.Workspace.ID.String(),
			"spent_amount":     domain.FormatMoney(mustMoney(res.Workspace.SpentAmount)),
			"remaining_budget": domain.RemainingBudget(res.Workspace.BudgetAmount, res.Workspace.SpentAmount),
			"billing_cycle":    res.Workspace.BillingCycle,
		},
	})
}

func (h *OrderHandlers) Delete(c *gin.Context) {
	userID, ok := currentUserID(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": gin.H{"code": "unauthorized", "message": "unauthorized", "details": gin.H{}}})
		return
	}
	wsID, err := uuid.Parse(c.Param("workspace_id"))
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid workspace_id", "details": gin.H{}}})
		return
	}
	orderID, err := uuid.Parse(c.Param("order_id"))
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid order_id", "details": gin.H{}}})
		return
	}
	if err := h.orders.Delete(c.Request.Context(), userID, wsID, orderID); err != nil {
		writeError(c, err)
		return
	}
	c.Status(http.StatusNoContent)
}

func orderJSON(o domain.Order) gin.H {
	var stapleID any
	if o.StapleID != nil {
		stapleID = o.StapleID.String()
	}
	var qty any
	if o.Quantity != nil {
		qty = *o.Quantity
	}
	var price any
	if o.Price != nil {
		price = *o.Price
	}
	var purchasedBy any
	if o.PurchasedBy != nil {
		purchasedBy = o.PurchasedBy.String()
	}
	var purchasedAt any
	if o.PurchasedAt != nil {
		purchasedAt = o.PurchasedAt.UTC().Format(timeRFC3339)
	}
	return gin.H{
		"id":             o.ID.String(),
		"workspace_id":   o.WorkspaceID.String(),
		"workspace_name": o.WorkspaceName,
		"staple_id":      stapleID,
		"name":           o.Name,
		"status":         string(o.Status),
		"billing_cycle":  o.BillingCycle,
		"quantity":       qty,
		"price":          price,
		"created_by":     o.CreatedBy.String(),
		"purchased_by":   purchasedBy,
		"purchased_at":   purchasedAt,
		"created_at":     o.CreatedAt.UTC().Format(timeRFC3339),
	}
}
