package repository

import (
	"context"
	"errors"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
)

type UserRepository struct {
	pool *pgxpool.Pool
}

func NewUserRepository(pool *pgxpool.Pool) *UserRepository {
	return &UserRepository{pool: pool}
}

func (r *UserRepository) Create(ctx context.Context, email, passwordHash, displayName, locale, theme string) (domain.User, error) {
	if locale == "" {
		locale = "en-US"
	}
	if theme == "" {
		theme = "system"
	}
	var u domain.User
	err := r.pool.QueryRow(ctx, `
INSERT INTO users (email, password_hash, display_name, locale, theme)
VALUES ($1, $2, $3, $4, $5)
RETURNING id, email, password_hash, display_name, locale::text, theme::text, fcm_token, created_at, updated_at
`, email, passwordHash, displayName, locale, theme).Scan(
		&u.ID, &u.Email, &u.PasswordHash, &u.DisplayName, &u.Locale, &u.Theme, &u.FCMToken, &u.CreatedAt, &u.UpdatedAt,
	)
	if err != nil {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "23505" {
			return domain.User{}, domain.Wrap(domain.ErrConflict, "conflict", "email already registered")
		}
		return domain.User{}, err
	}
	return u, nil
}

func (r *UserRepository) GetByEmail(ctx context.Context, email string) (domain.User, error) {
	var u domain.User
	err := r.pool.QueryRow(ctx, `
SELECT id, email, password_hash, display_name, locale::text, theme::text, fcm_token, created_at, updated_at
FROM users WHERE lower(email) = lower($1)
`, email).Scan(
		&u.ID, &u.Email, &u.PasswordHash, &u.DisplayName, &u.Locale, &u.Theme, &u.FCMToken, &u.CreatedAt, &u.UpdatedAt,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return domain.User{}, domain.Wrap(domain.ErrNotFound, "not_found", "user not found")
	}
	return u, err
}

func (r *UserRepository) GetByID(ctx context.Context, id uuid.UUID) (domain.User, error) {
	var u domain.User
	err := r.pool.QueryRow(ctx, `
SELECT id, email, password_hash, display_name, locale::text, theme::text, fcm_token, created_at, updated_at
FROM users WHERE id = $1
`, id).Scan(
		&u.ID, &u.Email, &u.PasswordHash, &u.DisplayName, &u.Locale, &u.Theme, &u.FCMToken, &u.CreatedAt, &u.UpdatedAt,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return domain.User{}, domain.Wrap(domain.ErrNotFound, "not_found", "user not found")
	}
	return u, err
}

type UpdateUserInput struct {
	DisplayName *string
	Locale      *string
	Theme       *string
	FCMToken    *string
}

func (r *UserRepository) Update(ctx context.Context, id uuid.UUID, in UpdateUserInput) (domain.User, error) {
	u, err := r.GetByID(ctx, id)
	if err != nil {
		return domain.User{}, err
	}
	if in.DisplayName != nil {
		u.DisplayName = strings.TrimSpace(*in.DisplayName)
	}
	if in.Locale != nil {
		u.Locale = *in.Locale
	}
	if in.Theme != nil {
		u.Theme = *in.Theme
	}
	if in.FCMToken != nil {
		u.FCMToken = in.FCMToken
	}
	err = r.pool.QueryRow(ctx, `
UPDATE users
SET display_name = $2, locale = $3, theme = $4, fcm_token = $5, updated_at = $6
WHERE id = $1
RETURNING id, email, password_hash, display_name, locale::text, theme::text, fcm_token, created_at, updated_at
`, id, u.DisplayName, u.Locale, u.Theme, u.FCMToken, time.Now().UTC()).Scan(
		&u.ID, &u.Email, &u.PasswordHash, &u.DisplayName, &u.Locale, &u.Theme, &u.FCMToken, &u.CreatedAt, &u.UpdatedAt,
	)
	return u, err
}
