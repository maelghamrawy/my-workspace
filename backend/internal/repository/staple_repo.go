package repository

import (
	"context"
	"errors"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
)

type StapleRepository struct {
	pool *pgxpool.Pool
}

func NewStapleRepository(pool *pgxpool.Pool) *StapleRepository {
	return &StapleRepository{pool: pool}
}

func (r *StapleRepository) ListByWorkspace(ctx context.Context, workspaceID uuid.UUID) ([]domain.Staple, error) {
	rows, err := r.pool.Query(ctx, `
SELECT id, workspace_id, name, default_qty::text, notes, created_by, created_at, updated_at
FROM staples
WHERE workspace_id = $1
ORDER BY created_at ASC
`, workspaceID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]domain.Staple, 0)
	for rows.Next() {
		var s domain.Staple
		if err := rows.Scan(&s.ID, &s.WorkspaceID, &s.Name, &s.DefaultQty, &s.Notes, &s.CreatedBy, &s.CreatedAt, &s.UpdatedAt); err != nil {
			return nil, err
		}
		out = append(out, s)
	}
	return out, rows.Err()
}

func (r *StapleRepository) Create(ctx context.Context, workspaceID, createdBy uuid.UUID, name, defaultQty string, notes *string) (domain.Staple, error) {
	var s domain.Staple
	err := r.pool.QueryRow(ctx, `
INSERT INTO staples (workspace_id, name, default_qty, notes, created_by)
VALUES ($1, $2, $3::numeric, $4, $5)
RETURNING id, workspace_id, name, default_qty::text, notes, created_by, created_at, updated_at
`, workspaceID, name, defaultQty, notes, createdBy).Scan(
		&s.ID, &s.WorkspaceID, &s.Name, &s.DefaultQty, &s.Notes, &s.CreatedBy, &s.CreatedAt, &s.UpdatedAt,
	)
	if err != nil {
		return domain.Staple{}, mapStapleWriteErr(err)
	}
	return s, nil
}

func (r *StapleRepository) Update(ctx context.Context, workspaceID, stapleID uuid.UUID, name, defaultQty string, notes *string) (domain.Staple, error) {
	var s domain.Staple
	err := r.pool.QueryRow(ctx, `
UPDATE staples
SET name = $3, default_qty = $4::numeric, notes = $5, updated_at = now()
WHERE id = $1 AND workspace_id = $2
RETURNING id, workspace_id, name, default_qty::text, notes, created_by, created_at, updated_at
`, stapleID, workspaceID, name, defaultQty, notes).Scan(
		&s.ID, &s.WorkspaceID, &s.Name, &s.DefaultQty, &s.Notes, &s.CreatedBy, &s.CreatedAt, &s.UpdatedAt,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return domain.Staple{}, domain.Wrap(domain.ErrNotFound, "not_found", "staple not found")
	}
	if err != nil {
		return domain.Staple{}, mapStapleWriteErr(err)
	}
	return s, nil
}

func (r *StapleRepository) Delete(ctx context.Context, workspaceID, stapleID uuid.UUID) error {
	tag, err := r.pool.Exec(ctx, `DELETE FROM staples WHERE id = $1 AND workspace_id = $2`, stapleID, workspaceID)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return domain.Wrap(domain.ErrNotFound, "not_found", "staple not found")
	}
	return nil
}

func (r *StapleRepository) GetByID(ctx context.Context, workspaceID, stapleID uuid.UUID) (domain.Staple, error) {
	var s domain.Staple
	err := r.pool.QueryRow(ctx, `
SELECT id, workspace_id, name, default_qty::text, notes, created_by, created_at, updated_at
FROM staples WHERE id = $1 AND workspace_id = $2
`, stapleID, workspaceID).Scan(
		&s.ID, &s.WorkspaceID, &s.Name, &s.DefaultQty, &s.Notes, &s.CreatedBy, &s.CreatedAt, &s.UpdatedAt,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return domain.Staple{}, domain.Wrap(domain.ErrNotFound, "not_found", "staple not found")
	}
	return s, err
}

func mapStapleWriteErr(err error) error {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		switch pgErr.Code {
		case "23505":
			return domain.Wrap(domain.ErrConflict, "conflict", "staple name already exists in this workspace")
		case "P0001":
			return domain.Wrap(domain.ErrValidation, "validation_failed", "staples are allowed only on recurring workspaces")
		}
		if pgErr.Message == "staples are allowed only on recurring workspaces" {
			return domain.Wrap(domain.ErrValidation, "validation_failed", "staples are allowed only on recurring workspaces")
		}
	}
	return err
}
