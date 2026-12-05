package repository

import (
	"context"
	"crypto/rand"
	"errors"
	"fmt"
	"math/big"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
)

type WorkspaceRepository struct {
	pool *pgxpool.Pool
}

func NewWorkspaceRepository(pool *pgxpool.Pool) *WorkspaceRepository {
	return &WorkspaceRepository{pool: pool}
}

func (r *WorkspaceRepository) Create(ctx context.Context, name string, typ domain.WorkspaceType, renewalDay *int16, activeMonth *string, budget string, alertLabel *string, createdBy uuid.UUID) (domain.Workspace, error) {
	var ws domain.Workspace
	var err error
	for attempt := 0; attempt < 5; attempt++ {
		code, genErr := randomInviteCode(8)
		if genErr != nil {
			return domain.Workspace{}, genErr
		}
		err = r.pool.QueryRow(ctx, `
WITH created AS (
  INSERT INTO workspaces (name, type, renewal_day, active_month, budget_amount, invite_code, created_by, alert_label)
  VALUES ($1, $2, $3, $4, $5::numeric, $6, $7, $8)
  RETURNING id, name, type::text, renewal_day, active_month, budget_amount::text, invite_code, created_by, created_at, updated_at, alert_label
), member AS (
  INSERT INTO workspace_members (workspace_id, user_id)
  SELECT id, $7 FROM created
)
SELECT id, name, type, renewal_day, active_month, budget_amount, invite_code, created_by, created_at, updated_at, alert_label
FROM created
`, name, string(typ), renewalDay, activeMonth, budget, code, createdBy, alertLabel).Scan(
			&ws.ID, &ws.Name, &ws.Type, &ws.RenewalDay, &ws.ActiveMonth, &ws.BudgetAmount, &ws.InviteCode, &ws.CreatedBy, &ws.CreatedAt, &ws.UpdatedAt, &ws.AlertLabel,
		)
		if err == nil {
			ws.SpentAmount = "0.00"
			ws.BillingCycle = domain.CurrentBillingCycle(time.Now())
			return ws, nil
		}
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "23505" {
			continue
		}
		return domain.Workspace{}, err
	}
	return domain.Workspace{}, domain.Wrap(domain.ErrConflict, "conflict", "could not allocate invite_code")
}

func (r *WorkspaceRepository) ListForUser(ctx context.Context, userID uuid.UUID, view string, now time.Time) ([]domain.Workspace, error) {
	rows, err := r.pool.Query(ctx, `
SELECT w.id, w.name, w.type::text, w.renewal_day, w.active_month, w.budget_amount::text, w.invite_code, w.created_by, w.created_at, w.updated_at, w.alert_label,
       COALESCE(s.spent_amount::text, '0.00') AS spent_amount
FROM workspaces w
JOIN workspace_members m ON m.workspace_id = w.id
LEFT JOIN workspace_cycle_spend s
  ON s.workspace_id = w.id AND s.billing_cycle = $2
WHERE m.user_id = $1
ORDER BY w.created_at DESC
`, userID, domain.CurrentBillingCycle(now))
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	cycle := domain.CurrentBillingCycle(now)
	out := make([]domain.Workspace, 0)
	for rows.Next() {
		var ws domain.Workspace
		if err := rows.Scan(&ws.ID, &ws.Name, &ws.Type, &ws.RenewalDay, &ws.ActiveMonth, &ws.BudgetAmount, &ws.InviteCode, &ws.CreatedBy, &ws.CreatedAt, &ws.UpdatedAt, &ws.AlertLabel, &ws.SpentAmount); err != nil {
			return nil, err
		}
		ws.BillingCycle = cycle
		if view == "home" && !domain.IsVisibleOnHome(ws, now) {
			continue
		}
		out = append(out, ws)
	}
	return out, rows.Err()
}

func (r *WorkspaceRepository) GetByID(ctx context.Context, id uuid.UUID, now time.Time) (domain.Workspace, error) {
	cycle := domain.CurrentBillingCycle(now)
	var ws domain.Workspace
	err := r.pool.QueryRow(ctx, `
SELECT w.id, w.name, w.type::text, w.renewal_day, w.active_month, w.budget_amount::text, w.invite_code, w.created_by, w.created_at, w.updated_at, w.alert_label,
       COALESCE(s.spent_amount::text, '0.00'),
       COALESCE((SELECT COUNT(*) FROM orders o WHERE o.workspace_id = w.id AND o.billing_cycle = $2 AND o.status = 'pending'), 0),
       COALESCE((SELECT COUNT(*) FROM orders o WHERE o.workspace_id = w.id AND o.billing_cycle = $2 AND o.status = 'purchased'), 0)
FROM workspaces w
LEFT JOIN workspace_cycle_spend s ON s.workspace_id = w.id AND s.billing_cycle = $2
WHERE w.id = $1
`, id, cycle).Scan(
		&ws.ID, &ws.Name, &ws.Type, &ws.RenewalDay, &ws.ActiveMonth, &ws.BudgetAmount, &ws.InviteCode, &ws.CreatedBy, &ws.CreatedAt, &ws.UpdatedAt, &ws.AlertLabel,
		&ws.SpentAmount, &ws.PendingCount, &ws.PurchasedCount,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return domain.Workspace{}, domain.Wrap(domain.ErrNotFound, "not_found", "workspace not found")
	}
	ws.BillingCycle = cycle
	return ws, err
}

func (r *WorkspaceRepository) Update(ctx context.Context, id uuid.UUID, name *string, budget *string, renewalDay *int16, alertLabel *string, setAlertLabel bool, now time.Time) (domain.Workspace, error) {
	ws, err := r.GetByID(ctx, id, now)
	if err != nil {
		return domain.Workspace{}, err
	}
	if name != nil {
		ws.Name = *name
	}
	if budget != nil {
		ws.BudgetAmount = *budget
	}
	if renewalDay != nil {
		if ws.Type != domain.WorkspaceRecurring {
			return domain.Workspace{}, domain.Wrap(domain.ErrValidation, "validation_failed", "renewal_day only applies to recurring workspaces")
		}
		ws.RenewalDay = renewalDay
	}
	if setAlertLabel {
		ws.AlertLabel = alertLabel
	}
	_, err = r.pool.Exec(ctx, `
UPDATE workspaces
SET name = $2, budget_amount = $3::numeric, renewal_day = $4, alert_label = $5, updated_at = now()
WHERE id = $1
`, id, ws.Name, ws.BudgetAmount, ws.RenewalDay, ws.AlertLabel)
	if err != nil {
		return domain.Workspace{}, err
	}
	return r.GetByID(ctx, id, now)
}

func (r *WorkspaceRepository) Delete(ctx context.Context, id uuid.UUID) error {
	tag, err := r.pool.Exec(ctx, `DELETE FROM workspaces WHERE id = $1`, id)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return domain.Wrap(domain.ErrNotFound, "not_found", "workspace not found")
	}
	return nil
}

func (r *WorkspaceRepository) IsMember(ctx context.Context, workspaceID, userID uuid.UUID) (bool, error) {
	var exists bool
	err := r.pool.QueryRow(ctx, `
SELECT EXISTS(
  SELECT 1 FROM workspace_members WHERE workspace_id = $1 AND user_id = $2
)`, workspaceID, userID).Scan(&exists)
	return exists, err
}

func (r *WorkspaceRepository) JoinByInvite(ctx context.Context, inviteCode string, userID uuid.UUID, now time.Time) (domain.Workspace, error) {
	var wsID uuid.UUID
	err := r.pool.QueryRow(ctx, `SELECT id FROM workspaces WHERE invite_code = $1`, inviteCode).Scan(&wsID)
	if errors.Is(err, pgx.ErrNoRows) {
		return domain.Workspace{}, domain.Wrap(domain.ErrNotFound, "not_found", "invite code not found")
	}
	if err != nil {
		return domain.Workspace{}, err
	}
	_, err = r.pool.Exec(ctx, `
INSERT INTO workspace_members (workspace_id, user_id)
VALUES ($1, $2)
ON CONFLICT DO NOTHING
`, wsID, userID)
	if err != nil {
		return domain.Workspace{}, err
	}
	return r.GetByID(ctx, wsID, now)
}

func (r *WorkspaceRepository) ListMembers(ctx context.Context, workspaceID uuid.UUID) ([]domain.WorkspaceMember, error) {
	rows, err := r.pool.Query(ctx, `
SELECT m.workspace_id, m.user_id, u.display_name, m.joined_at
FROM workspace_members m
JOIN users u ON u.id = m.user_id
WHERE m.workspace_id = $1
ORDER BY m.joined_at ASC
`, workspaceID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]domain.WorkspaceMember, 0)
	for rows.Next() {
		var m domain.WorkspaceMember
		if err := rows.Scan(&m.WorkspaceID, &m.UserID, &m.DisplayName, &m.JoinedAt); err != nil {
			return nil, err
		}
		out = append(out, m)
	}
	return out, rows.Err()
}

// ListRecurring lists all recurring workspaces (for renewal scanning).
func (r *WorkspaceRepository) ListRecurring(ctx context.Context) ([]domain.Workspace, error) {
	rows, err := r.pool.Query(ctx, `
SELECT id, name, type::text, renewal_day, active_month, budget_amount::text, invite_code, created_by, created_at, updated_at
FROM workspaces
WHERE type = 'recurring'
ORDER BY created_at ASC
`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]domain.Workspace, 0)
	for rows.Next() {
		var ws domain.Workspace
		if err := rows.Scan(&ws.ID, &ws.Name, &ws.Type, &ws.RenewalDay, &ws.ActiveMonth, &ws.BudgetAmount, &ws.InviteCode, &ws.CreatedBy, &ws.CreatedAt, &ws.UpdatedAt); err != nil {
			return nil, err
		}
		out = append(out, ws)
	}
	return out, rows.Err()
}

// ListMemberFCMTokens returns non-empty FCM tokens for workspace members,
// optionally excluding one user (e.g. the actor who triggered the notify).
func (r *WorkspaceRepository) ListMemberFCMTokens(ctx context.Context, workspaceID uuid.UUID, excludeUserID *uuid.UUID) ([]string, error) {
	q := `
SELECT u.fcm_token
FROM workspace_members m
JOIN users u ON u.id = m.user_id
WHERE m.workspace_id = $1
  AND u.fcm_token IS NOT NULL
  AND length(trim(u.fcm_token)) > 0
`
	args := []any{workspaceID}
	if excludeUserID != nil {
		q += ` AND m.user_id <> $2`
		args = append(args, *excludeUserID)
	}
	rows, err := r.pool.Query(ctx, q, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]string, 0)
	for rows.Next() {
		var tok string
		if err := rows.Scan(&tok); err != nil {
			return nil, err
		}
		out = append(out, tok)
	}
	return out, rows.Err()
}

func randomInviteCode(n int) (string, error) {
	const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	out := make([]byte, n)
	for i := 0; i < n; i++ {
		v, err := rand.Int(rand.Reader, big.NewInt(int64(len(alphabet))))
		if err != nil {
			return "", fmt.Errorf("invite code: %w", err)
		}
		out[i] = alphabet[v.Int64()]
	}
	return string(out), nil
}
