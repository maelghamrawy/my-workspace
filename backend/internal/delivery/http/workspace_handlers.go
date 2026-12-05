package httpdelivery

import (
	"encoding/json"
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
		AlertLabel   *string `json:"alert_label"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid json body", "details": gin.H{}}})
		return
	}
	ws, err := h.workspaces.Create(c.Request.Context(), userID, usecase.CreateWorkspaceInput{
		Name: req.Name, Type: domain.WorkspaceType(req.Type), RenewalDay: req.RenewalDay, ActiveMonth: req.ActiveMonth, BudgetAmount: req.BudgetAmount, AlertLabel: req.AlertLabel,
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
	var req map[string]json.RawMessage
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid json body", "details": gin.H{}}})
		return
	}
	in := usecase.UpdateWorkspaceInput{}
	if raw, ok := req["name"]; ok {
		var name string
		if err := json.Unmarshal(raw, &name); err != nil {
			c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid name", "details": gin.H{}}})
			return
		}
		in.Name = &name
	}
	if raw, ok := req["budget_amount"]; ok {
		var budget string
		if err := json.Unmarshal(raw, &budget); err != nil {
			c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid budget_amount", "details": gin.H{}}})
			return
		}
		in.BudgetAmount = &budget
	}
	if raw, ok := req["renewal_day"]; ok {
		var day int16
		if err := json.Unmarshal(raw, &day); err != nil {
			c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid renewal_day", "details": gin.H{}}})
			return
		}
		in.RenewalDay = &day
	}
	if raw, ok := req["alert_label"]; ok {
		in.SetAlertLabel = true
		if string(raw) != "null" {
			var label string
			if err := json.Unmarshal(raw, &label); err != nil {
				c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid alert_label", "details": gin.H{}}})
				return
			}
			in.AlertLabel = &label
		}
	}
	ws, err := h.workspaces.Update(c.Request.Context(), userID, wsID, in)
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
