package repository

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
)

type OrderRepository struct {
	pool *pgxpool.Pool
}

func NewOrderRepository(pool *pgxpool.Pool) *OrderRepository {
	return &OrderRepository{pool: pool}
}

func (r *OrderRepository) ListByWorkspace(ctx context.Context, workspaceID uuid.UUID, billingCycle string, status *domain.OrderStatus) ([]domain.Order, error) {
	q := `
SELECT o.id, o.workspace_id, w.name, o.staple_id, o.name, o.status::text, o.billing_cycle,
       o.quantity::text, o.price::text, o.created_by, o.purchased_by, o.purchased_at, o.created_at, o.updated_at
FROM orders o
JOIN workspaces w ON w.id = o.workspace_id
WHERE o.workspace_id = $1 AND o.billing_cycle = $2
`
	args := []any{workspaceID, billingCycle}
	if status != nil {
		q += ` AND o.status = $3`
		args = append(args, string(*status))
	}
	q += ` ORDER BY o.created_at ASC`

	rows, err := r.pool.Query(ctx, q, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	return scanOrders(rows)
}

func (r *OrderRepository) ListPendingForUser(ctx context.Context, userID uuid.UUID, billingCycle string) ([]domain.Order, error) {
	rows, err := r.pool.Query(ctx, `
SELECT o.id, o.workspace_id, w.name, o.staple_id, o.name, o.status::text, o.billing_cycle,
       o.quantity::text, o.price::text, o.created_by, o.purchased_by, o.purchased_at, o.created_at, o.updated_at
FROM orders o
JOIN workspaces w ON w.id = o.workspace_id
JOIN workspace_members m ON m.workspace_id = o.workspace_id
WHERE m.user_id = $1
  AND o.status = 'pending'
  AND o.billing_cycle = $2
ORDER BY o.created_at ASC
`, userID, billingCycle)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	return scanOrders(rows)
}

func (r *OrderRepository) Create(ctx context.Context, workspaceID, createdBy uuid.UUID, name, billingCycle string, stapleID *uuid.UUID) (domain.Order, error) {
	var o domain.Order
	err := r.pool.QueryRow(ctx, `
WITH created AS (
  INSERT INTO orders (workspace_id, staple_id, name, status, billing_cycle, created_by)
  VALUES ($1, $2, $3, 'pending', $4, $5)
  RETURNING id, workspace_id, staple_id, name, status::text, billing_cycle,
            quantity::text, price::text, created_by, purchased_by, purchased_at, created_at, updated_at
)
SELECT c.id, c.workspace_id, w.name, c.staple_id, c.name, c.status, c.billing_cycle,
       c.quantity, c.price, c.created_by, c.purchased_by, c.purchased_at, c.created_at, c.updated_at
FROM created c
JOIN workspaces w ON w.id = c.workspace_id
`, workspaceID, stapleID, name, billingCycle, createdBy).Scan(
		&o.ID, &o.WorkspaceID, &o.WorkspaceName, &o.StapleID, &o.Name, &o.Status, &o.BillingCycle,
		&o.Quantity, &o.Price, &o.CreatedBy, &o.PurchasedBy, &o.PurchasedAt, &o.CreatedAt, &o.UpdatedAt,
	)
	return o, err
}

// CreateFromStapleIdempotent inserts a pending order for a staple/cycle.
// Returns (order, true, nil) when inserted, (zero, false, nil) when skipped by unique conflict.
func (r *OrderRepository) CreateFromStapleIdempotent(ctx context.Context, workspaceID, createdBy, stapleID uuid.UUID, name, billingCycle string) (domain.Order, bool, error) {
	var o domain.Order
	err := r.pool.QueryRow(ctx, `
WITH created AS (
  INSERT INTO orders (workspace_id, staple_id, name, status, billing_cycle, created_by)
  VALUES ($1, $2, $3, 'pending', $4, $5)
  ON CONFLICT (workspace_id, staple_id, billing_cycle) WHERE staple_id IS NOT NULL
  DO NOTHING
  RETURNING id, workspace_id, staple_id, name, status::text, billing_cycle,
            quantity::text, price::text, created_by, purchased_by, purchased_at, created_at, updated_at
)
SELECT c.id, c.workspace_id, w.name, c.staple_id, c.name, c.status, c.billing_cycle,
       c.quantity, c.price, c.created_by, c.purchased_by, c.purchased_at, c.created_at, c.updated_at
FROM created c
JOIN workspaces w ON w.id = c.workspace_id
`, workspaceID, stapleID, name, billingCycle, createdBy).Scan(
		&o.ID, &o.WorkspaceID, &o.WorkspaceName, &o.StapleID, &o.Name, &o.Status, &o.BillingCycle,
		&o.Quantity, &o.Price, &o.CreatedBy, &o.PurchasedBy, &o.PurchasedAt, &o.CreatedAt, &o.UpdatedAt,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return domain.Order{}, false, nil
	}
	if err != nil {
		return domain.Order{}, false, err
	}
	return o, true, nil
}

// SummaryForUser aggregates purchased spend by workspace and billing cycle in [from, to].
func (r *OrderRepository) SummaryForUser(ctx context.Context, userID uuid.UUID, from, to string) ([]domain.ReportWorkspace, error) {
	rows, err := r.pool.Query(ctx, `
WITH member_ws AS (
  SELECT w.id, w.name, w.type::text AS type, w.budget_amount::text AS budget_amount
  FROM workspaces w
  JOIN workspace_members m ON m.workspace_id = w.id
  WHERE m.user_id = $1
),
cycles AS (
  SELECT o.workspace_id, o.billing_cycle, COUNT(*)::int AS order_count
  FROM orders o
  JOIN member_ws w ON w.id = o.workspace_id
  WHERE o.status = 'purchased'
    AND o.billing_cycle >= $2
    AND o.billing_cycle <= $3
  GROUP BY o.workspace_id, o.billing_cycle
)
SELECT w.id, w.name, w.type, w.budget_amount,
       c.billing_cycle,
       COALESCE(s.spent_amount::text, '0.00') AS spent_amount,
       COALESCE(c.order_count, 0) AS order_count
FROM member_ws w
LEFT JOIN cycles c ON c.workspace_id = w.id
LEFT JOIN workspace_cycle_spend s
  ON s.workspace_id = w.id AND s.billing_cycle = c.billing_cycle
ORDER BY w.name ASC, c.billing_cycle ASC NULLS LAST
`, userID, from, to)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	byID := map[uuid.UUID]*domain.ReportWorkspace{}
	order := make([]uuid.UUID, 0)
	for rows.Next() {
		var (
			wsID                                      uuid.UUID
			name, typ, budget                         string
			cycle, spent                              *string
			orderCount                                *int
		)
		if err := rows.Scan(&wsID, &name, &typ, &budget, &cycle, &spent, &orderCount); err != nil {
			return nil, err
		}
		rw, ok := byID[wsID]
		if !ok {
			rw = &domain.ReportWorkspace{
				WorkspaceID:   wsID,
				WorkspaceName: name,
				Type:          domain.WorkspaceType(typ),
				Cycles:        make([]domain.ReportCycle, 0),
			}
			byID[wsID] = rw
			order = append(order, wsID)
		}
		if cycle == nil {
			continue
		}
		spentAmt := "0.00"
		if spent != nil {
			spentAmt = *spent
		}
		count := 0
		if orderCount != nil {
			count = *orderCount
		}
		rw.Cycles = append(rw.Cycles, domain.ReportCycle{
			BillingCycle: *cycle,
			BudgetAmount: budget,
			SpentAmount:  spentAmt,
			OrderCount:   count,
		})
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	out := make([]domain.ReportWorkspace, 0, len(order))
	for _, id := range order {
		out = append(out, *byID[id])
	}
	return out, nil
}

// ConsumptionForUser returns purchased product totals for a billing cycle across member workspaces.
func (r *OrderRepository) ConsumptionForUser(ctx context.Context, userID uuid.UUID, billingCycle string) ([]domain.ConsumptionItem, error) {
	rows, err := r.pool.Query(ctx, `
SELECT o.name,
       COALESCE(SUM(o.quantity), 0)::text AS quantity_total,
       COALESCE(SUM(o.quantity * o.price), 0)::text AS spend_total,
       COUNT(*)::int AS purchase_count,
       w.id, w.name
FROM orders o
JOIN workspaces w ON w.id = o.workspace_id
JOIN workspace_members m ON m.workspace_id = o.workspace_id
WHERE m.user_id = $1
  AND o.status = 'purchased'
  AND o.billing_cycle = $2
GROUP BY w.id, w.name, lower(o.name), o.name
ORDER BY w.name ASC, o.name ASC
`, userID, billingCycle)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]domain.ConsumptionItem, 0)
	for rows.Next() {
		var item domain.ConsumptionItem
		if err := rows.Scan(&item.Name, &item.QuantityTotal, &item.SpendTotal, &item.PurchaseCount, &item.WorkspaceID, &item.WorkspaceName); err != nil {
			return nil, err
		}
		out = append(out, item)
	}
	return out, rows.Err()
}

func (r *OrderRepository) GetByID(ctx context.Context, workspaceID, orderID uuid.UUID) (domain.Order, error) {
	var o domain.Order
	err := r.pool.QueryRow(ctx, `
SELECT o.id, o.workspace_id, w.name, o.staple_id, o.name, o.status::text, o.billing_cycle,
       o.quantity::text, o.price::text, o.created_by, o.purchased_by, o.purchased_at, o.created_at, o.updated_at
FROM orders o
JOIN workspaces w ON w.id = o.workspace_id
WHERE o.id = $1 AND o.workspace_id = $2
`, orderID, workspaceID).Scan(
		&o.ID, &o.WorkspaceID, &o.WorkspaceName, &o.StapleID, &o.Name, &o.Status, &o.BillingCycle,
		&o.Quantity, &o.Price, &o.CreatedBy, &o.PurchasedBy, &o.PurchasedAt, &o.CreatedAt, &o.UpdatedAt,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return domain.Order{}, domain.Wrap(domain.ErrNotFound, "not_found", "order not found")
	}
	return o, err
}

func (r *OrderRepository) UpdateName(ctx context.Context, workspaceID, orderID uuid.UUID, name string) (domain.Order, error) {
	tag, err := r.pool.Exec(ctx, `
UPDATE orders SET name = $3, updated_at = now()
WHERE id = $1 AND workspace_id = $2 AND status = 'pending'
`, orderID, workspaceID, name)
	if err != nil {
		return domain.Order{}, err
	}
	if tag.RowsAffected() == 0 {
		o, getErr := r.GetByID(ctx, workspaceID, orderID)
		if getErr != nil {
			return domain.Order{}, getErr
		}
		if o.Status != domain.OrderPending {
			return domain.Order{}, domain.Wrap(domain.ErrValidation, "validation_failed", "only pending orders can be updated")
		}
		return domain.Order{}, domain.Wrap(domain.ErrNotFound, "not_found", "order not found")
	}
	return r.GetByID(ctx, workspaceID, orderID)
}

func (r *OrderRepository) DeletePending(ctx context.Context, workspaceID, orderID uuid.UUID) error {
	o, err := r.GetByID(ctx, workspaceID, orderID)
	if err != nil {
		return err
	}
	if o.Status == domain.OrderPurchased {
		return domain.Wrap(domain.ErrConflict, "conflict", "purchased orders cannot be deleted")
	}
	tag, err := r.pool.Exec(ctx, `
DELETE FROM orders WHERE id = $1 AND workspace_id = $2 AND status = 'pending'
`, orderID, workspaceID)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return domain.Wrap(domain.ErrNotFound, "not_found", "order not found")
	}
	return nil
}

type PurchaseResult struct {
	Order     domain.Order
	Workspace domain.Workspace
}

func (r *OrderRepository) Purchase(ctx context.Context, workspaceID, orderID, purchaser uuid.UUID, quantity, price string, now time.Time) (PurchaseResult, error) {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return PurchaseResult{}, err
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var o domain.Order
	err = tx.QueryRow(ctx, `
SELECT o.id, o.workspace_id, w.name, o.staple_id, o.name, o.status::text, o.billing_cycle,
       o.quantity::text, o.price::text, o.created_by, o.purchased_by, o.purchased_at, o.created_at, o.updated_at
FROM orders o
JOIN workspaces w ON w.id = o.workspace_id
WHERE o.id = $1 AND o.workspace_id = $2
FOR UPDATE OF o
`, orderID, workspaceID).Scan(
		&o.ID, &o.WorkspaceID, &o.WorkspaceName, &o.StapleID, &o.Name, &o.Status, &o.BillingCycle,
		&o.Quantity, &o.Price, &o.CreatedBy, &o.PurchasedBy, &o.PurchasedAt, &o.CreatedAt, &o.UpdatedAt,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return PurchaseResult{}, domain.Wrap(domain.ErrNotFound, "not_found", "order not found")
	}
	if err != nil {
		return PurchaseResult{}, err
	}
	if o.Status != domain.OrderPending {
		return PurchaseResult{}, domain.Wrap(domain.ErrConflict, "conflict", "order is already purchased")
	}

	lineTotal, err := domain.PurchaseLineTotal(quantity, price)
	if err != nil {
		return PurchaseResult{}, err
	}

	err = tx.QueryRow(ctx, `
UPDATE orders
SET status = 'purchased',
    quantity = $3::numeric,
    price = $4::numeric,
    purchased_by = $5,
    purchased_at = $6,
    updated_at = now()
WHERE id = $1 AND workspace_id = $2
RETURNING id, workspace_id, staple_id, name, status::text, billing_cycle,
          quantity::text, price::text, created_by, purchased_by, purchased_at, created_at, updated_at
`, orderID, workspaceID, quantity, price, purchaser, now.UTC()).Scan(
		&o.ID, &o.WorkspaceID, &o.StapleID, &o.Name, &o.Status, &o.BillingCycle,
		&o.Quantity, &o.Price, &o.CreatedBy, &o.PurchasedBy, &o.PurchasedAt, &o.CreatedAt, &o.UpdatedAt,
	)
	if err != nil {
		return PurchaseResult{}, mapNumericOverflow(err)
	}

	_, err = tx.Exec(ctx, `
INSERT INTO workspace_cycle_spend (workspace_id, billing_cycle, spent_amount, updated_at)
VALUES ($1, $2, $3::numeric, now())
ON CONFLICT (workspace_id, billing_cycle)
DO UPDATE SET spent_amount = workspace_cycle_spend.spent_amount + EXCLUDED.spent_amount,
              updated_at = now()
`, workspaceID, o.BillingCycle, lineTotal)
	if err != nil {
		if mapped := mapNumericOverflow(err); mapped != err {
			return PurchaseResult{}, mapped
		}
		return PurchaseResult{}, fmt.Errorf("update spend: %w", err)
	}

	var ws domain.Workspace
	err = tx.QueryRow(ctx, `
SELECT w.id, w.name, w.type::text, w.renewal_day, w.active_month, w.budget_amount::text, w.invite_code, w.created_by, w.created_at, w.updated_at,
       COALESCE(s.spent_amount::text, '0.00'),
       COALESCE((SELECT COUNT(*) FROM orders ox WHERE ox.workspace_id = w.id AND ox.billing_cycle = $2 AND ox.status = 'pending'), 0),
       COALESCE((SELECT COUNT(*) FROM orders ox WHERE ox.workspace_id = w.id AND ox.billing_cycle = $2 AND ox.status = 'purchased'), 0)
FROM workspaces w
LEFT JOIN workspace_cycle_spend s ON s.workspace_id = w.id AND s.billing_cycle = $2
WHERE w.id = $1
`, workspaceID, o.BillingCycle).Scan(
		&ws.ID, &ws.Name, &ws.Type, &ws.RenewalDay, &ws.ActiveMonth, &ws.BudgetAmount, &ws.InviteCode, &ws.CreatedBy, &ws.CreatedAt, &ws.UpdatedAt,
		&ws.SpentAmount, &ws.PendingCount, &ws.PurchasedCount,
	)
	if err != nil {
		return PurchaseResult{}, err
	}
	ws.BillingCycle = o.BillingCycle
	o.WorkspaceName = ws.Name

	if err := tx.Commit(ctx); err != nil {
		return PurchaseResult{}, err
	}
	return PurchaseResult{Order: o, Workspace: ws}, nil
}

func scanOrders(rows pgx.Rows) ([]domain.Order, error) {
	out := make([]domain.Order, 0)
	for rows.Next() {
		var o domain.Order
		if err := rows.Scan(
			&o.ID, &o.WorkspaceID, &o.WorkspaceName, &o.StapleID, &o.Name, &o.Status, &o.BillingCycle,
			&o.Quantity, &o.Price, &o.CreatedBy, &o.PurchasedBy, &o.PurchasedAt, &o.CreatedAt, &o.UpdatedAt,
		); err != nil {
			return nil, err
		}
		out = append(out, o)
	}
	return out, rows.Err()
}

func mapNumericOverflow(err error) error {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		if pgErr.Code == "22003" || strings.Contains(strings.ToLower(pgErr.Message), "numeric field overflow") {
			return domain.Wrap(domain.ErrValidation, "validation_failed", "numeric value exceeds allowed range")
		}
	}
	if err != nil && strings.Contains(strings.ToLower(err.Error()), "numeric field overflow") {
		return domain.Wrap(domain.ErrValidation, "validation_failed", "numeric value exceeds allowed range")
	}
	return err
}
