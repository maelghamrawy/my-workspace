package firebase

import (
	"context"
	"log"
	"os"
	"sync"

	firebase "firebase.google.com/go/v4"
	"firebase.google.com/go/v4/messaging"
	"google.golang.org/api/option"

	"github.com/maelghamrawy/my-workspace/backend/internal/usecase"
)

// NewNotifier returns a Firebase Admin FCM notifier when credentials are
// configured, otherwise a no-op that logs and succeeds (local/dev fallback).
//
// Credentials resolution order:
//  1. FIREBASE_CREDENTIALS_FILE (JSON service-account path)
//  2. GOOGLE_APPLICATION_CREDENTIALS
func NewNotifier(ctx context.Context) usecase.PushNotifier {
	credFile := os.Getenv("FIREBASE_CREDENTIALS_FILE")
	if credFile == "" {
		credFile = os.Getenv("GOOGLE_APPLICATION_CREDENTIALS")
	}
	if credFile == "" {
		log.Printf("fcm: no credentials configured; using noop notifier")
		return usecase.NoopNotifier{}
	}
	if _, err := os.Stat(credFile); err != nil {
		log.Printf("fcm: credentials file unavailable (%v); using noop notifier", err)
		return usecase.NoopNotifier{}
	}
	app, err := firebase.NewApp(ctx, nil, option.WithCredentialsFile(credFile))
	if err != nil {
		log.Printf("fcm: firebase init failed (%v); using noop notifier", err)
		return usecase.NoopNotifier{}
	}
	client, err := app.Messaging(ctx)
	if err != nil {
		log.Printf("fcm: messaging client failed (%v); using noop notifier", err)
		return usecase.NoopNotifier{}
	}
	return &Client{client: client}
}

type Client struct {
	client *messaging.Client
}

func (c *Client) Notify(ctx context.Context, tokens []string, title, body string, data map[string]string) error {
	if len(tokens) == 0 {
		return nil
	}
	msg := &messaging.MulticastMessage{
		Tokens: tokens,
		Notification: &messaging.Notification{
			Title: title,
			Body:  body,
		},
		Data: data,
	}
	_, err := c.client.SendEachForMulticast(ctx, msg)
	return err
}

// RecordingNotifier captures sends for tests.
type RecordingNotifier struct {
	Mu   sync.Mutex
	Sent []RecordedPush
}

type RecordedPush struct {
	Tokens []string
	Title  string
	Body   string
	Data   map[string]string
}

func (r *RecordingNotifier) Notify(_ context.Context, tokens []string, title, body string, data map[string]string) error {
	r.Mu.Lock()
	defer r.Mu.Unlock()
	cp := make([]string, len(tokens))
	copy(cp, tokens)
	dataCopy := map[string]string{}
	for k, v := range data {
		dataCopy[k] = v
	}
	r.Sent = append(r.Sent, RecordedPush{Tokens: cp, Title: title, Body: body, Data: dataCopy})
	return nil
}
