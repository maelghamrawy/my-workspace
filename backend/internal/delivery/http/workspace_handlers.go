package httpdelivery

import (
	"net/http"

	"github.com/gin-gonic/gin"
	"github.com/google/uuid"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
	"github.com/maelghamrawy/my-workspace/backend/internal/usecase"
)

type WorkspaceHandlers struct {
	workspaces *usecase.WorkspaceUsecase
}

func NewWorkspaceHandlers(workspaces *usecase.WorkspaceUsecase) *WorkspaceHandlers {
	return &WorkspaceHandlers{workspaces: workspaces}
}

func (h *WorkspaceHandlers) List(c *gin.Context) {
	userID, ok := currentUserID(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": gin.H{"code": "unauthorized", "message": "unauthorized", "details": gin.H{}}})
		return
	}
	view := c.DefaultQuery("view", "home")
	items, err := h.workspaces.List(c.Request.Context(), userID, view)
	if err != nil {
		writeError(c, err)
		return
	}
	out := make([]gin.H, 0, len(items))
	for _, ws := range items {
		out = append(out, workspaceJSON(ws))
	}
	c.JSON(http.StatusOK, gin.H{"items": out})
}

func (h *WorkspaceHandlers) Create(c *gin.Context) {
	userID, ok := currentUserID(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": gin.H{"code": "unauthorized", "message": "unauthorized", "details": gin.H{}}})
		return
	}
	var req struct {
		Name         string  `json:"name"`
		Type         string  `json:"type"`
		RenewalDay   *int16  `json:"renewal_day"`
		ActiveMonth  *string `json:"active_month"`
		BudgetAmount string  `json:"budget_amount"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid json body", "details": gin.H{}}})
		return
	}
	ws, err := h.workspaces.Create(c.Request.Context(), userID, usecase.CreateWorkspaceInput{
		Name: req.Name, Type: domain.WorkspaceType(req.Type), RenewalDay: req.RenewalDay, ActiveMonth: req.ActiveMonth, BudgetAmount: req.BudgetAmount,
	})
	if err != nil {
		writeError(c, err)
		return
	}
	c.JSON(http.StatusCreated, workspaceJSON(ws))
}

func (h *WorkspaceHandlers) Get(c *gin.Context) {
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
	ws, err := h.workspaces.Get(c.Request.Context(), userID, wsID)
	if err != nil {
		writeError(c, err)
		return
	}
	c.JSON(http.StatusOK, workspaceJSON(ws))
}

func (h *WorkspaceHandlers) Update(c *gin.Context) {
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
		Name         *string `json:"name"`
		BudgetAmount *string `json:"budget_amount"`
		RenewalDay   *int16  `json:"renewal_day"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid json body", "details": gin.H{}}})
		return
	}
	ws, err := h.workspaces.Update(c.Request.Context(), userID, wsID, usecase.UpdateWorkspaceInput{
		Name: req.Name, BudgetAmount: req.BudgetAmount, RenewalDay: req.RenewalDay,
	})
	if err != nil {
		writeError(c, err)
		return
	}
	c.JSON(http.StatusOK, workspaceJSON(ws))
}

func (h *WorkspaceHandlers) Delete(c *gin.Context) {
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
	if err := h.workspaces.Delete(c.Request.Context(), userID, wsID); err != nil {
		writeError(c, err)
		return
	}
	c.Status(http.StatusNoContent)
}

func (h *WorkspaceHandlers) Join(c *gin.Context) {
	userID, ok := currentUserID(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": gin.H{"code": "unauthorized", "message": "unauthorized", "details": gin.H{}}})
		return
	}
	var req struct {
		InviteCode string `json:"invite_code"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid json body", "details": gin.H{}}})
		return
	}
	ws, err := h.workspaces.Join(c.Request.Context(), userID, req.InviteCode)
	if err != nil {
		writeError(c, err)
		return
	}
	c.JSON(http.StatusOK, workspaceJSON(ws))
}

func (h *WorkspaceHandlers) Members(c *gin.Context) {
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
	items, err := h.workspaces.Members(c.Request.Context(), userID, wsID)
	if err != nil {
		writeError(c, err)
		return
	}
	out := make([]gin.H, 0, len(items))
	for _, m := range items {
		out = append(out, gin.H{
			"user_id":      m.UserID.String(),
			"display_name": m.DisplayName,
			"joined_at":    m.JoinedAt.UTC().Format(timeRFC3339),
		})
	}
	c.JSON(http.StatusOK, gin.H{"items": out})
}
