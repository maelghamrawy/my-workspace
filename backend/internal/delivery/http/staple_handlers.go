package httpdelivery

import (
	"net/http"

	"github.com/gin-gonic/gin"
	"github.com/google/uuid"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
	"github.com/maelghamrawy/my-workspace/backend/internal/usecase"
)

type StapleHandlers struct {
	staples *usecase.StapleUsecase
}

func NewStapleHandlers(staples *usecase.StapleUsecase) *StapleHandlers {
	return &StapleHandlers{staples: staples}
}

func (h *StapleHandlers) List(c *gin.Context) {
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
	items, err := h.staples.List(c.Request.Context(), userID, wsID)
	if err != nil {
		writeError(c, err)
		return
	}
	out := make([]gin.H, 0, len(items))
	for _, s := range items {
		out = append(out, stapleJSON(s))
	}
	c.JSON(http.StatusOK, gin.H{"items": out})
}

func (h *StapleHandlers) Create(c *gin.Context) {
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
		Name       string  `json:"name"`
		DefaultQty string  `json:"default_qty"`
		Notes      *string `json:"notes"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid json body", "details": gin.H{}}})
		return
	}
	s, err := h.staples.Create(c.Request.Context(), userID, wsID, usecase.CreateStapleInput{
		Name: req.Name, DefaultQty: req.DefaultQty, Notes: req.Notes,
	})
	if err != nil {
		writeError(c, err)
		return
	}
	c.JSON(http.StatusCreated, stapleJSON(s))
}

func (h *StapleHandlers) Update(c *gin.Context) {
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
	stapleID, err := uuid.Parse(c.Param("staple_id"))
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid staple_id", "details": gin.H{}}})
		return
	}
	var req struct {
		Name       *string `json:"name"`
		DefaultQty *string `json:"default_qty"`
		Notes      *string `json:"notes"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid json body", "details": gin.H{}}})
		return
	}
	s, err := h.staples.Update(c.Request.Context(), userID, wsID, stapleID, usecase.UpdateStapleInput{
		Name: req.Name, DefaultQty: req.DefaultQty, Notes: req.Notes,
	})
	if err != nil {
		writeError(c, err)
		return
	}
	c.JSON(http.StatusOK, stapleJSON(s))
}

func (h *StapleHandlers) Delete(c *gin.Context) {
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
	stapleID, err := uuid.Parse(c.Param("staple_id"))
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "validation_failed", "message": "invalid staple_id", "details": gin.H{}}})
		return
	}
	if err := h.staples.Delete(c.Request.Context(), userID, wsID, stapleID); err != nil {
		writeError(c, err)
		return
	}
	c.Status(http.StatusNoContent)
}

func stapleJSON(s domain.Staple) gin.H {
	var notes any
	if s.Notes != nil {
		notes = *s.Notes
	}
	return gin.H{
		"id":           s.ID.String(),
		"workspace_id": s.WorkspaceID.String(),
		"name":         s.Name,
		"default_qty":  s.DefaultQty,
		"notes":        notes,
		"created_at":   s.CreatedAt.UTC().Format(timeRFC3339),
	}
}
