package usecase

import "context"

// PushNotifier sends FCM (or equivalent) push notifications.
type PushNotifier interface {
	Notify(ctx context.Context, tokens []string, title, body string, data map[string]string) error
}

// NoopNotifier is used when Firebase credentials are not configured.
type NoopNotifier struct{}

func (NoopNotifier) Notify(context.Context, []string, string, string, map[string]string) error {
	return nil
}
