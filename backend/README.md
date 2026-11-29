# My Workspace Backend

Go API for auth and workspaces (ticket #3).

## Quick start

```bash
cp .env.example .env
docker compose up -d
go run ./cmd/api
```

API base: `http://localhost:8080/v1`

## Tests

```bash
# unit tests always run
go test ./internal/domain ./internal/pkg/...

# full suite (integration skips if Postgres is down)
go test ./...
```

With Postgres up:

```bash
docker compose up -d
set DATABASE_URL=postgres://myworkspace:myworkspace@localhost:5432/myworkspace?sslmode=disable
go test ./...
```
