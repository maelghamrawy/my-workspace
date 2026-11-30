# My Workspace Backend

Go API for auth, workspaces, orders, reports, FCM, and cron renewals.

## Quick start

```bash
cp .env.example .env
docker compose up -d
go run ./cmd/api
```

API base: `http://localhost:8080/v1`

Optional renewal worker (daily staple → pending order copy):

```bash
go run ./cmd/worker
# or one-shot: RUN_RENEWAL_ONCE=1 go run ./cmd/worker
```

FCM: set `FIREBASE_CREDENTIALS_FILE` (or `GOOGLE_APPLICATION_CREDENTIALS`) to a service-account JSON path. When unset, push sends are a local no-op.

## Tests

```bash
go vet ./...
go test ./...
```

With Postgres up:

```bash
docker compose up -d
# Compose maps host 5433 → container 5432
set DATABASE_URL=postgres://myworkspace:myworkspace@localhost:5433/myworkspace?sslmode=disable
go test ./...
```
