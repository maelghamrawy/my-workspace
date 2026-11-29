package httpdelivery

import "testing"

func TestRedactAccessToken(t *testing.T) {
	in := "/v1/ws?access_token=secret.jwt.value&foo=bar"
	got := redactAccessToken(in)
	want := "/v1/ws?access_token=[REDACTED]&foo=bar"
	if got != want {
		t.Fatalf("got %q want %q", got, want)
	}
	if redactAccessToken("/v1/healthz") != "/v1/healthz" {
		t.Fatal("paths without token must be unchanged")
	}
}
