package domain

import (
	"strings"
	"time"

	"github.com/google/uuid"
)

type User struct {
	ID           uuid.UUID
	Email        string
	PasswordHash string
	DisplayName  string
	Locale       string
	Theme        string
	FCMToken     *string
	CreatedAt    time.Time
	UpdatedAt    time.Time
}

func NormalizeEmail(email string) string {
	return strings.ToLower(strings.TrimSpace(email))
}

func ValidateDisplayName(name string) error {
	n := strings.TrimSpace(name)
	if len(n) < 1 || len(n) > 80 {
		return Wrap(ErrValidation, "validation_failed", "display_name must be 1-80 characters")
	}
	return nil
}

// ValidateDisplayNameOptional allows omit/empty on register; non-empty values
// must still be 1–80 characters after trim.
func ValidateDisplayNameOptional(name string) error {
	n := strings.TrimSpace(name)
	if n == "" {
		return nil
	}
	if len(n) > 80 {
		return Wrap(ErrValidation, "validation_failed", "display_name must be 1-80 characters")
	}
	return nil
}

func ValidateLocale(locale string) error {
	switch locale {
	case "ar-EG", "en-US", "":
		return nil
	default:
		return Wrap(ErrValidation, "validation_failed", "locale must be ar-EG or en-US")
	}
}

func ValidateTheme(theme string) error {
	switch theme {
	case "system", "light", "dark", "":
		return nil
	default:
		return Wrap(ErrValidation, "validation_failed", "theme must be system, light, or dark")
	}
}
