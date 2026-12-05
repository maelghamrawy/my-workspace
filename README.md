# My Workspace (Bayt)

Collaborative household shopping, monthly budget, and product consumption tracker.

| Path | Role |
|------|------|
| `docs/` | Architecture, DB schema, API contract, Supabase setup |
| `backend/` | Legacy Go API (`cmd/api`) + cron worker (`cmd/worker`) |
| `mobile/` | Flutter client (Riverpod, go_router, easy_localization, Supabase) |
| `supabase/` | Schema/RLS migrations, Edge Functions, SQL tests |

> **Active migration branch:** `supabase` — Flutter talks to Supabase (Auth, Postgres RLS, RPCs, Realtime, Edge Functions). The Go backend remains for reference / Dio fallback when Supabase dart-defines are unset.

## Prerequisites

- Flutter 3.50+ (Dart 3.14+) for the mobile app
- Docker **or** local PostgreSQL 16 (for Go backend / SQL tests)
- Go 1.22+ (optional — only if running the legacy API)
- A Supabase project (for the `supabase` branch end-to-end)

## Quick start — `supabase` branch (recommended)

### 1. Supabase project

Follow [`docs/SUPABASE_SETUP.md`](docs/SUPABASE_SETUP.md): apply migrations `0001`–`0008`, enable `pg_cron` / `pg_net`, deploy Edge Functions (`--no-verify-jwt` on workers), configure Firebase FCM and the notification worker secret via `private.set_notification_worker_config`. Invite link hosting: [`docs/INVITE_LINKS.md`](docs/INVITE_LINKS.md). Engagement pushes: [`docs/ENGAGEMENT_NOTIFICATIONS.md`](docs/ENGAGEMENT_NOTIFICATIONS.md).

### 2. Flutter

```bash
cd mobile
flutter pub get
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY
```

Reports load via `get_reports_summary` / `get_consumption_report`. PDF and Excel exports are generated **on-device** (IBM Plex Sans Arabic + RTL when locale is Arabic).

### 3. Checks

```bash
cd mobile
flutter analyze
flutter test
```

SQL RLS / RPC tests (local Postgres 16 + auth stubs — see setup guide):

```bash
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rls_smoke_test.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rpc_and_cron_test.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rls_idor_hardening_test.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/alert_label_rls_test.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/invite_token_join_test.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rotate_invite_token_test.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/engagement_notifications_test.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/notification_worker_config_test.sql
```

### 4. iOS App Store builds (no local Mac)

Use [`.github/workflows/ios-build.yml`](.github/workflows/ios-build.yml) on GitHub `macos-latest`. Secrets are named in the workflow header; never commit certificates or `.p8` keys.

---

## Legacy Go API (optional / Dio fallback)

### PostgreSQL

```bash
cd backend
cp .env.example .env   # if you do not already have one
docker compose up -d
```

Compose publishes Postgres on **host port 5433** → container `5432`.

```text
postgres://myworkspace:myworkspace@localhost:5433/myworkspace?sslmode=disable
```

### Go API

```bash
cd backend
go run ./cmd/api
```

Listens on `http://localhost:8080` (`/v1/...`).

### Flutter without Supabase defines

```bash
cd mobile
flutter run
# Android emulator:
flutter run \
  --dart-define=API_BASE_URL=http://10.0.2.2:8080/v1 \
  --dart-define=WS_URL=ws://10.0.2.2:8080/v1/ws
```

When `SUPABASE_URL` / `SUPABASE_ANON_KEY` are absent, providers fall back to Dio + WebSocket against this API.

## Auth note

`POST /v1/auth/register` accepts an omitted/empty `display_name`. The app then routes to Name Setup and calls `PATCH /v1/me`. See `docs/API_CONTRACT.md`. On Supabase, profiles are created by the `handle_new_user` trigger.
