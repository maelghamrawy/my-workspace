package domain

import (
	"fmt"
	"math"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
)

// Matches PostgreSQL NUMERIC(12, 2) for money columns (budget, price, spend).
const maxMoney = 9_999_999_999.99

type WorkspaceType string

const (
	WorkspaceRecurring WorkspaceType = "recurring"
	WorkspaceOneTime   WorkspaceType = "one_time"
)

type Workspace struct {
	ID             uuid.UUID
	Name           string
	Type           WorkspaceType
	RenewalDay     *int16
	ActiveMonth    *string
	AlertLabel     *string
	BudgetAmount   string
	InviteCode     string
	CreatedBy      uuid.UUID
	CreatedAt      time.Time
	UpdatedAt      time.Time
	SpentAmount    string
	BillingCycle   string
	PendingCount   int
	PurchasedCount int
}

const MaxAlertLabelLen = 60

// NormalizeAlertLabel trims and validates optional alert button text.
// Empty input yields nil. Over-long input is a validation error.
func NormalizeAlertLabel(raw string) (*string, error) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return nil, nil
	}
	if len([]rune(trimmed)) > MaxAlertLabelLen {
		return nil, Wrap(ErrValidation, "validation_failed", "alert_label must be at most 60 characters")
	}
	return &trimmed, nil
}

type WorkspaceMember struct {
	WorkspaceID uuid.UUID
	UserID      uuid.UUID
	DisplayName string
	JoinedAt    time.Time
}

var monthRE = regexp.MustCompile(`^[0-9]{4}-(0[1-9]|1[0-2])$`)

func CurrentBillingCycle(now time.Time) string {
	return now.UTC().Format("2006-01")
}

func ValidateWorkspaceCreate(name string, typ WorkspaceType, renewalDay *int16, activeMonth *string, budget string) error {
	n := strings.TrimSpace(name)
	if len(n) < 1 || len(n) > 120 {
		return Wrap(ErrValidation, "validation_failed", "name must be 1-120 characters")
	}
	if _, err := ParseMoney(budget); err != nil {
		return err
	}
	switch typ {
	case WorkspaceRecurring:
		if renewalDay == nil || *renewalDay < 1 || *renewalDay > 31 {
			return Wrap(ErrValidation, "validation_failed", "renewal_day is required for recurring workspaces")
		}
		if activeMonth != nil {
			return Wrap(ErrValidation, "validation_failed", "active_month must be null for recurring workspaces")
		}
	case WorkspaceOneTime:
		if activeMonth == nil || !monthRE.MatchString(*activeMonth) {
			return Wrap(ErrValidation, "validation_failed", "active_month is required for one_time workspaces")
		}
		if renewalDay != nil {
			return Wrap(ErrValidation, "validation_failed", "renewal_day must be null for one_time workspaces")
		}
	default:
		return Wrap(ErrValidation, "validation_failed", "type must be recurring or one_time")
	}
	return nil
}

func IsVisibleOnHome(ws Workspace, now time.Time) bool {
	switch ws.Type {
	case WorkspaceRecurring:
		return true
	case WorkspaceOneTime:
		if ws.ActiveMonth == nil {
			return false
		}
		return *ws.ActiveMonth == CurrentBillingCycle(now)
	default:
		return false
	}
}

func ParseMoney(s string) (float64, error) {
	if strings.TrimSpace(s) == "" {
		s = "0"
	}
	v, err := strconv.ParseFloat(s, 64)
	if err != nil {
		return 0, Wrap(ErrValidation, "validation_failed", fmt.Sprintf("invalid money value: %s", s))
	}
	if math.IsNaN(v) || math.IsInf(v, 0) {
		return 0, Wrap(ErrValidation, "validation_failed", fmt.Sprintf("invalid money value: %s", s))
	}
	if v < 0 {
		return 0, Wrap(ErrValidation, "validation_failed", "budget_amount must be >= 0")
	}
	if v > maxMoney {
		return 0, Wrap(ErrValidation, "validation_failed", "money value exceeds allowed range")
	}
	return v, nil
}

func FormatMoney(v float64) string {
	return strconv.FormatFloat(v, 'f', 2, 64)
}

func RemainingBudget(budget, spent string) string {
	b, _ := ParseMoney(budget)
	s, _ := ParseMoney(spent)
	return FormatMoney(b - s)
}
