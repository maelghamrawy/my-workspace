package usecase

import (
	"bytes"
	"context"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jung-kurt/gofpdf"
	"github.com/xuri/excelize/v2"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
	"github.com/maelghamrawy/my-workspace/backend/internal/repository"
)

type ReportUsecase struct {
	orders *repository.OrderRepository
	now    func() time.Time
}

func NewReportUsecase(orders *repository.OrderRepository) *ReportUsecase {
	return &ReportUsecase{orders: orders, now: time.Now}
}

func (u *ReportUsecase) Summary(ctx context.Context, userID uuid.UUID, from, to string) (domain.ReportSummary, error) {
	now := u.now().UTC()
	if to == "" {
		to = domain.CurrentBillingCycle(now)
	}
	if from == "" {
		from = to
	}
	if err := domain.ValidateBillingCycle(from); err != nil {
		return domain.ReportSummary{}, err
	}
	if err := domain.ValidateBillingCycle(to); err != nil {
		return domain.ReportSummary{}, err
	}
	if from > to {
		return domain.ReportSummary{}, domain.Wrap(domain.ErrValidation, "validation_failed", "from must be <= to")
	}
	workspaces, err := u.orders.SummaryForUser(ctx, userID, from, to)
	if err != nil {
		return domain.ReportSummary{}, err
	}
	return domain.ReportSummary{From: from, To: to, Workspaces: workspaces}, nil
}

func (u *ReportUsecase) Consumption(ctx context.Context, userID uuid.UUID, billingCycle string) (domain.ConsumptionReport, error) {
	cycle := billingCycle
	if cycle == "" {
		cycle = domain.CurrentBillingCycle(u.now().UTC())
	}
	if err := domain.ValidateBillingCycle(cycle); err != nil {
		return domain.ConsumptionReport{}, err
	}
	items, err := u.orders.ConsumptionForUser(ctx, userID, cycle)
	if err != nil {
		return domain.ConsumptionReport{}, err
	}
	return domain.ConsumptionReport{BillingCycle: cycle, Items: items}, nil
}

func (u *ReportUsecase) ExportPDF(ctx context.Context, userID uuid.UUID, from, to string) ([]byte, string, error) {
	summary, err := u.Summary(ctx, userID, from, to)
	if err != nil {
		return nil, "", err
	}
	pdf := gofpdf.New("P", "mm", "A4", "")
	pdf.SetTitle("Workspace Report", false)
	pdf.AddPage()
	pdf.SetFont("Arial", "B", 16)
	pdf.Cell(40, 10, "Monthly Report")
	pdf.Ln(12)
	pdf.SetFont("Arial", "", 11)
	pdf.Cell(40, 8, fmt.Sprintf("From %s to %s", summary.From, summary.To))
	pdf.Ln(10)
	for _, ws := range summary.Workspaces {
		pdf.SetFont("Arial", "B", 12)
		pdf.Cell(40, 8, fmt.Sprintf("%s (%s)", ws.WorkspaceName, ws.Type))
		pdf.Ln(8)
		pdf.SetFont("Arial", "", 10)
		if len(ws.Cycles) == 0 {
			pdf.Cell(40, 6, "  (no purchased cycles in range)")
			pdf.Ln(6)
			continue
		}
		for _, c := range ws.Cycles {
			pdf.Cell(40, 6, fmt.Sprintf("  %s  budget=%s  spent=%s  orders=%d",
				c.BillingCycle, c.BudgetAmount, c.SpentAmount, c.OrderCount))
			pdf.Ln(6)
		}
	}
	var buf bytes.Buffer
	if err := pdf.Output(&buf); err != nil {
		return nil, "", err
	}
	filename := fmt.Sprintf("report-%s-%s.pdf", summary.From, summary.To)
	return buf.Bytes(), filename, nil
}

func (u *ReportUsecase) ExportXLSX(ctx context.Context, userID uuid.UUID, from, to string) ([]byte, string, error) {
	summary, err := u.Summary(ctx, userID, from, to)
	if err != nil {
		return nil, "", err
	}
	f := excelize.NewFile()
	defer func() { _ = f.Close() }()
	sheet := f.GetSheetName(0)
	_ = f.SetSheetName(sheet, "Summary")
	headers := []string{"Workspace", "Type", "Billing Cycle", "Budget", "Spent", "Order Count"}
	for i, h := range headers {
		cell, _ := excelize.CoordinatesToCellName(i+1, 1)
		_ = f.SetCellValue("Summary", cell, h)
	}
	row := 2
	for _, ws := range summary.Workspaces {
		if len(ws.Cycles) == 0 {
			_ = f.SetCellValue("Summary", fmt.Sprintf("A%d", row), ws.WorkspaceName)
			_ = f.SetCellValue("Summary", fmt.Sprintf("B%d", row), string(ws.Type))
			row++
			continue
		}
		for _, c := range ws.Cycles {
			_ = f.SetCellValue("Summary", fmt.Sprintf("A%d", row), ws.WorkspaceName)
			_ = f.SetCellValue("Summary", fmt.Sprintf("B%d", row), string(ws.Type))
			_ = f.SetCellValue("Summary", fmt.Sprintf("C%d", row), c.BillingCycle)
			_ = f.SetCellValue("Summary", fmt.Sprintf("D%d", row), c.BudgetAmount)
			_ = f.SetCellValue("Summary", fmt.Sprintf("E%d", row), c.SpentAmount)
			_ = f.SetCellValue("Summary", fmt.Sprintf("F%d", row), c.OrderCount)
			row++
		}
	}
	var buf bytes.Buffer
	if err := f.Write(&buf); err != nil {
		return nil, "", err
	}
	filename := fmt.Sprintf("report-%s-%s.xlsx", summary.From, summary.To)
	return buf.Bytes(), filename, nil
}
