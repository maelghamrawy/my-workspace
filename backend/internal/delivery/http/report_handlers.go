package httpdelivery

import (
	"net/http"

	"github.com/gin-gonic/gin"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
	"github.com/maelghamrawy/my-workspace/backend/internal/usecase"
)

type ReportHandlers struct {
	reports *usecase.ReportUsecase
}

func NewReportHandlers(reports *usecase.ReportUsecase) *ReportHandlers {
	return &ReportHandlers{reports: reports}
}

func (h *ReportHandlers) Summary(c *gin.Context) {
	userID, ok := currentUserID(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": gin.H{"code": "unauthorized", "message": "unauthorized", "details": gin.H{}}})
		return
	}
	summary, err := h.reports.Summary(c.Request.Context(), userID, c.Query("from"), c.Query("to"))
	if err != nil {
		writeError(c, err)
		return
	}
	workspaces := make([]gin.H, 0, len(summary.Workspaces))
	for _, ws := range summary.Workspaces {
		cycles := make([]gin.H, 0, len(ws.Cycles))
		for _, cy := range ws.Cycles {
			cycles = append(cycles, gin.H{
				"billing_cycle": cy.BillingCycle,
				"budget_amount": domain.FormatMoney(mustMoney(cy.BudgetAmount)),
				"spent_amount":  domain.FormatMoney(mustMoney(cy.SpentAmount)),
				"order_count":   cy.OrderCount,
			})
		}
		workspaces = append(workspaces, gin.H{
			"workspace_id":   ws.WorkspaceID.String(),
			"workspace_name": ws.WorkspaceName,
			"type":           string(ws.Type),
			"cycles":         cycles,
		})
	}
	c.JSON(http.StatusOK, gin.H{
		"from":       summary.From,
		"to":         summary.To,
		"workspaces": workspaces,
	})
}

func (h *ReportHandlers) Consumption(c *gin.Context) {
	userID, ok := currentUserID(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": gin.H{"code": "unauthorized", "message": "unauthorized", "details": gin.H{}}})
		return
	}
	report, err := h.reports.Consumption(c.Request.Context(), userID, c.Query("billing_cycle"))
	if err != nil {
		writeError(c, err)
		return
	}
	items := make([]gin.H, 0, len(report.Items))
	for _, it := range report.Items {
		items = append(items, gin.H{
			"name":           it.Name,
			"quantity_total": it.QuantityTotal,
			"spend_total":    domain.FormatMoney(mustMoney(it.SpendTotal)),
			"purchase_count": it.PurchaseCount,
			"workspace_id":   it.WorkspaceID.String(),
			"workspace_name": it.WorkspaceName,
		})
	}
	c.JSON(http.StatusOK, gin.H{
		"billing_cycle": report.BillingCycle,
		"items":         items,
	})
}

func (h *ReportHandlers) ExportPDF(c *gin.Context) {
	userID, ok := currentUserID(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": gin.H{"code": "unauthorized", "message": "unauthorized", "details": gin.H{}}})
		return
	}
	data, filename, err := h.reports.ExportPDF(c.Request.Context(), userID, c.Query("from"), c.Query("to"))
	if err != nil {
		writeError(c, err)
		return
	}
	c.Header("Content-Disposition", "attachment; filename="+filename)
	c.Data(http.StatusOK, "application/pdf", data)
}

func (h *ReportHandlers) ExportXLSX(c *gin.Context) {
	userID, ok := currentUserID(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": gin.H{"code": "unauthorized", "message": "unauthorized", "details": gin.H{}}})
		return
	}
	data, filename, err := h.reports.ExportXLSX(c.Request.Context(), userID, c.Query("from"), c.Query("to"))
	if err != nil {
		writeError(c, err)
		return
	}
	c.Header("Content-Disposition", "attachment; filename="+filename)
	c.Data(http.StatusOK, "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", data)
}
