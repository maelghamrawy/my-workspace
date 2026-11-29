package domain

import (
	"fmt"
	"math"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
)

// Matches PostgreSQL NUMERIC(12, 3) for order/staple quantities.
const maxQuantity = 999_999_999.999

type OrderStatus string

const (
	OrderPending   OrderStatus = "pending"
	OrderPurchased OrderStatus = "purchased"
)

type Order struct {
	ID            uuid.UUID
	WorkspaceID   uuid.UUID
	WorkspaceName string
	StapleID      *uuid.UUID
	Name          string
	Status        OrderStatus
	BillingCycle  string
	Quantity      *string
	Price         *string
	CreatedBy     uuid.UUID
	PurchasedBy   *uuid.UUID
	PurchasedAt   *time.Time
	CreatedAt     time.Time
	UpdatedAt     time.Time
}

func ValidateBillingCycle(cycle string) error {
	if !monthRE.MatchString(cycle) {
		return Wrap(ErrValidation, "validation_failed", "billing_cycle must be YYYY-MM")
	}
	return nil
}

func ValidateOrderName(name string) error {
	n := strings.TrimSpace(name)
	if len(n) < 1 || len(n) > 160 {
		return Wrap(ErrValidation, "validation_failed", "name must be 1-160 characters")
	}
	return nil
}

func ParseQuantity(s string) (float64, error) {
	if strings.TrimSpace(s) == "" {
		return 0, Wrap(ErrValidation, "validation_failed", "quantity is required")
	}
	v, err := strconv.ParseFloat(s, 64)
	if err != nil {
		return 0, Wrap(ErrValidation, "validation_failed", fmt.Sprintf("invalid quantity: %s", s))
	}
	if math.IsNaN(v) || math.IsInf(v, 0) {
		return 0, Wrap(ErrValidation, "validation_failed", fmt.Sprintf("invalid quantity: %s", s))
	}
	if math.Abs(v) > maxQuantity {
		return 0, Wrap(ErrValidation, "validation_failed", "quantity exceeds allowed range")
	}
	return v, nil
}

func FormatQuantity(v float64) string {
	return strconv.FormatFloat(v, 'f', 3, 64)
}

func ValidatePurchaseAmounts(quantity, price string) error {
	q, err := ParseQuantity(quantity)
	if err != nil {
		return err
	}
	if q <= 0 {
		return Wrap(ErrValidation, "validation_failed", "quantity must be > 0")
	}
	p, err := ParseMoney(price)
	if err != nil {
		return err
	}
	if p < 0 {
		return Wrap(ErrValidation, "validation_failed", "price must be >= 0")
	}
	return nil
}

func PurchaseLineTotal(quantity, price string) (string, error) {
	if err := ValidatePurchaseAmounts(quantity, price); err != nil {
		return "", err
	}
	q, _ := ParseQuantity(quantity)
	p, _ := ParseMoney(price)
	total := q * p
	if math.IsInf(total, 0) || total > maxMoney {
		return "", Wrap(ErrValidation, "validation_failed", "line total exceeds allowed range")
	}
	return FormatMoney(total), nil
}
