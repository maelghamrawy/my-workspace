package usecase

import (
	"context"
	"strings"
	"time"

	"github.com/google/uuid"
	"golang.org/x/crypto/bcrypt"

	"github.com/maelghamrawy/my-workspace/backend/internal/domain"
	"github.com/maelghamrawy/my-workspace/backend/internal/pkg/authjwt"
	"github.com/maelghamrawy/my-workspace/backend/internal/repository"
)

type AuthUsecase struct {
	users *repository.UserRepository
	jwt   *authjwt.Manager
	now   func() time.Time
}

func NewAuthUsecase(users *repository.UserRepository, jwt *authjwt.Manager) *AuthUsecase {
	return &AuthUsecase{users: users, jwt: jwt, now: time.Now}
}

type TokenPair struct {
	User         domain.User
	AccessToken  string
	RefreshToken string
	ExpiresIn    int64
}

type RegisterInput struct {
	Email       string
	Password    string
	DisplayName string
	Locale      string
	Theme       string
}

func (u *AuthUsecase) Register(ctx context.Context, in RegisterInput) (TokenPair, error) {
	email := domain.NormalizeEmail(in.Email)
	if email == "" || !strings.Contains(email, "@") {
		return TokenPair{}, domain.Wrap(domain.ErrValidation, "validation_failed", "email is required")
	}
	if len(in.Password) < 8 {
		return TokenPair{}, domain.Wrap(domain.ErrValidation, "validation_failed", "password must be at least 8 characters")
	}
	if err := domain.ValidateDisplayNameOptional(in.DisplayName); err != nil {
		return TokenPair{}, err
	}
	if err := domain.ValidateLocale(in.Locale); err != nil {
		return TokenPair{}, err
	}
	if err := domain.ValidateTheme(in.Theme); err != nil {
		return TokenPair{}, err
	}
	hash, err := bcrypt.GenerateFromPassword([]byte(in.Password), bcrypt.DefaultCost)
	if err != nil {
		return TokenPair{}, err
	}
	user, err := u.users.Create(ctx, email, string(hash), strings.TrimSpace(in.DisplayName), in.Locale, in.Theme)
	if err != nil {
		return TokenPair{}, err
	}
	return u.issue(user)
}

type LoginInput struct {
	Email    string
	Password string
}

func (u *AuthUsecase) Login(ctx context.Context, in LoginInput) (TokenPair, error) {
	user, err := u.users.GetByEmail(ctx, domain.NormalizeEmail(in.Email))
	if err != nil {
		return TokenPair{}, domain.Wrap(domain.ErrInvalidCredentials, "unauthorized", "invalid email or password")
	}
	if bcrypt.CompareHashAndPassword([]byte(user.PasswordHash), []byte(in.Password)) != nil {
		return TokenPair{}, domain.Wrap(domain.ErrInvalidCredentials, "unauthorized", "invalid email or password")
	}
	return u.issue(user)
}

func (u *AuthUsecase) Refresh(ctx context.Context, refreshToken string) (TokenPair, error) {
	claims, err := u.jwt.Parse(refreshToken, authjwt.TokenRefresh)
	if err != nil {
		return TokenPair{}, domain.Wrap(domain.ErrUnauthorized, "unauthorized", "invalid refresh token")
	}
	user, err := u.users.GetByID(ctx, claims.UserID)
	if err != nil {
		return TokenPair{}, domain.Wrap(domain.ErrUnauthorized, "unauthorized", "invalid refresh token")
	}
	return u.issue(user)
}

func (u *AuthUsecase) Me(ctx context.Context, userID uuid.UUID) (domain.User, error) {
	return u.users.GetByID(ctx, userID)
}

func (u *AuthUsecase) UpdateMe(ctx context.Context, userID uuid.UUID, in repository.UpdateUserInput) (domain.User, error) {
	if in.DisplayName != nil {
		if err := domain.ValidateDisplayName(*in.DisplayName); err != nil {
			return domain.User{}, err
		}
	}
	if in.Locale != nil {
		if err := domain.ValidateLocale(*in.Locale); err != nil {
			return domain.User{}, err
		}
	}
	if in.Theme != nil {
		if err := domain.ValidateTheme(*in.Theme); err != nil {
			return domain.User{}, err
		}
	}
	return u.users.Update(ctx, userID, in)
}

func (u *AuthUsecase) issue(user domain.User) (TokenPair, error) {
	access, refresh, expiresIn, err := u.jwt.IssuePair(user.ID, u.now().UTC())
	if err != nil {
		return TokenPair{}, err
	}
	return TokenPair{User: user, AccessToken: access, RefreshToken: refresh, ExpiresIn: expiresIn}, nil
}
