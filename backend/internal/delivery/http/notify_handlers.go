package httpdelivery

import (
	"net/http"

	"github.com/gin-gonic/gin"
	"github.com/google/uuid"

	"github.com/maelghamrawy/my-workspace/backend/internal/usecase"
)

type NotifyHandlers struct {
	notify *usecase.NotifyUsecase
}

func NewNotifyHandlers(notify *usecase.NotifyUsecase) *NotifyHandlers {
	return &NotifyHandlers{notify: notify}
}

func (h *NotifyHandlers) NotifyShopping(c *gin.Context) {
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
	if err := h.notify.NotifyShopping(c.Request.Context(), userID, wsID); err != nil {
		writeError(c, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"status": "ok"})
}
