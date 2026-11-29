package domain

import "github.com/google/uuid"

type ReportCycle struct {
	BillingCycle string
	BudgetAmount string
	SpentAmount  string
	OrderCount   int
}

type ReportWorkspace struct {
	WorkspaceID   uuid.UUID
	WorkspaceName string
	Type          WorkspaceType
	Cycles        []ReportCycle
}

type ReportSummary struct {
	From       string
	To         string
	Workspaces []ReportWorkspace
}

type ConsumptionItem struct {
	Name          string
	QuantityTotal string
	SpendTotal    string
	PurchaseCount int
	WorkspaceID   uuid.UUID
	WorkspaceName string
}

type ConsumptionReport struct {
	BillingCycle string
	Items        []ConsumptionItem
}
