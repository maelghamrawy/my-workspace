# My Workspace (Bayt)

Collaborative household shopping, monthly budget, and product consumption tracker.

| Path | Role |
|------|------|
| `docs/` | Architecture, DB schema, API contract |
| `backend/` | Go API (`cmd/api`) + cron worker (`cmd/worker`) |
| `mobile/` | Flutter client (Riverpod, go_router, easy_localization) |

## Prerequisites

- Docker (PostgreSQL 16)
- Go 1.22+
- Flutter 3.50+ (Dart 3.14)

## 1. PostgreSQL

```bash
cd backend
cp .env.example .env   # if you do not already have one
docker compose up -d
```

Compose publishes Postgres on **host port 5433** → container `5432`.

Default URL:

```text
postgres://myworkspace:myworkspace@localhost:5433/myworkspace?sslmode=disable
```

Set `DATABASE_URL` in `backend/.env` (and your shell when running tests) to match.

## 2. Go API

```bash
cd backend
go run ./cmd/api
```

Listens on `http://localhost:8080` (`/v1/...`). Migrations under `backend/migrations/` apply on startup.

## 3. Cron worker (optional)

Daily staple → pending-order renewal:

```bash
cd backend
go run ./cmd/worker
# one-shot: RUN_RENEWAL_ONCE=1 go run ./cmd/worker
```

## 4. Flutter app

```bash
cd mobile
flutter pub get
flutter run
```

Defaults: `http://localhost:8080/v1` and `ws://localhost:8080/v1/ws`.

**Android emulator** — `localhost` is the emulator, not the host. Use:

```bash
flutter run \
  --dart-define=API_BASE_URL=http://10.0.2.2:8080/v1 \
  --dart-define=WS_URL=ws://10.0.2.2:8080/v1/ws
```

## Checks

```bash
# Backend (Postgres must be up for integration tests)
cd backend
go vet ./...
DATABASE_URL='postgres://myworkspace:myworkspace@localhost:5433/myworkspace?sslmode=disable' go test ./...

# Mobile
cd mobile
flutter analyze
flutter test
```

## Auth note

`POST /v1/auth/register` accepts an omitted/empty `display_name`. The app then routes to Name Setup and calls `PATCH /v1/me`. See `docs/API_CONTRACT.md`.
