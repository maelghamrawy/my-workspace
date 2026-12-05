# Architecture — My Workspace

**Ticket:** maelghamrawy/my-workspace#1  
**Status:** Blueprint (no application code)  
**Stack:** Go 1.22+ API + Flutter (Dart 3+) mobile + PostgreSQL

## 1. Outcome

This document is the single source of truth for system shape before Build. Backend and mobile teams implement against this file and `API_CONTRACT.md`. The database shape lives in `DB_SCHEMA.sql`.

## 2. Glossary

| Term | Meaning |
|------|---------|
| Workspace | Shared household budget and shopping context |
| Recurring workspace | Repeats each month on `renewal_day` (1–31) |
| One-time workspace | Active for one `active_month`, then hidden from Home |
| Staple | Recurring template item. Exists only on recurring workspaces |
| Order | Concrete line item in a `billing_cycle` |
| Billing cycle | Month key `YYYY-MM` that scopes pending and purchased orders |
| Unified Pending Orders | Cross-workspace list of all `status = pending` orders |
| Invite code | Short typed join code (`invite_code`). Join grants full member access |
| Invite token | Unguessable deep-link secret (`invite_token`); see `docs/INVITE_LINKS.md` |
| Notification outbox | Server-only push queue with dedupe keys; see `docs/ENGAGEMENT_NOTIFICATIONS.md` |
| Billing period | Spend window `YYYY-MM` = `COALESCE(active_month, current UTC month)` |

## 3. System context

```text
[Flutter app]
    |  HTTPS REST + JWT
    |  WSS WebSocket
    v
[Go API (Gin)] ---- [PostgreSQL]
    |                      ^
    | cron renewals        |
    +----------------------+
    |
    +---- Firebase Admin (FCM push)
```

Actors:

- Member: authenticated user with full workspace rights after join or create
- System cron: copies staples into orders on `renewal_day`

External systems:

- PostgreSQL 16 for durable state
- Firebase Cloud Messaging for push alerts

## 4. Backend — Clean Architecture (Go)

### 4.1 Chosen libraries

| Concern | Choice |
|---------|--------|
| HTTP | Gin |
| SQL | `pgx` + `sqlc` |
| WebSocket | `gorilla/websocket` |
| Cron | `robfig/cron/v3` |
| Auth | JWT (Bearer) |
| Push | Firebase Admin Go SDK |

### 4.2 Folder structure

```text
backend/
  cmd/
    api/main.go
    worker/main.go          # cron renewals
  internal/
    domain/                 # entities + domain rules (no framework imports)
      user.go
      workspace.go
      staple.go
      order.go
      errors.go
    application/            # use cases / ports
      auth/
      workspace/
      staple/
      order/
      report/
      port/                 # interfaces: Repo, Clock, Notifier, Bus
    adapter/
      http/                 # Gin handlers, middleware, router
      ws/                   # WebSocket hub + handlers
      persistence/          # sqlc queries + repo adapters
      firebase/             # FCM notifier
      cron/                 # renewal jobs
    pkg/
      jwt/
      config/
  db/
    migrations/
    queries/                # sqlc .sql files
  docs/                     # OpenAPI export (later tickets)
  docker-compose.yml        # local PostgreSQL only (see §9)
  go.mod
```

### 4.3 Layer rules

1. `domain` holds entities and invariants only.
2. `application` orchestrates use cases through ports.
3. `adapter` talks to HTTP, WebSocket, SQL, FCM, and cron.
4. Adapters depend inward. Domain never imports adapters.

### 4.4 Domain invariants

1. `workspaces.type` is `recurring` or `one_time`.
2. Recurring workspaces require `renewal_day` in 1–31.
3. One-time workspaces require `active_month` as `YYYY-MM`.
4. Staples exist only when `workspaces.type = recurring`.
5. Staple renewal creates `orders` with `status = pending` for the new `billing_cycle`.
6. Renewal is idempotent per `(workspace_id, staple_id, billing_cycle)`.
7. Non-staple orders do not carry into the next cycle.
8. Purchase sets `quantity`, `price`, `status = purchased`, and updates spent budget.
9. Invite join grants full permissions. The product has no partial roles.

## 5. Mobile — Feature-First Clean Architecture (Flutter)

### 5.1 Chosen libraries

| Concern | Choice |
|---------|--------|
| State | Riverpod |
| Routing | `go_router` |
| HTTP | `dio` |
| WebSocket | `web_socket_channel` |
| i18n | `easy_localization` (`ar-EG`, `en-US`) |
| Speech | `speech_to_text` (`ar-EG` / `en-US`) |
| Push | `firebase_messaging` |

### 5.2 Folder structure

```text
mobile/
  lib/
    main.dart
    app.dart
    core/
      theme/                # Light + Dark ThemeData tokens
      l10n/                 # easy_localization assets + helpers
      network/              # dio client, JWT interceptor
      ws/                   # WebSocket client + event parser
      router/               # go_router + 4-tab shell
      widgets/              # shared compact cards (12–16 radius)
    features/
      auth/
        data/
        domain/
        presentation/
      home/                 # workspace list (hides ended one-time)
      workspace_detail/     # staples, pending, purchased-this-month
      pending_orders/       # unified pending across workspaces
      reports/              # history including ended one-time
      settings/             # locale, theme, profile (no avatars)
      speech/               # voice add helpers
    firebase_options.dart
  assets/
    translations/
      ar-EG.json
      en-US.json
  pubspec.yaml
```

### 5.3 State management

1. Each feature owns its Riverpod providers.
2. `core/network` and `core/ws` are shared infrastructure providers.
3. UI reads state through providers only.
4. Dispose WebSocket subscriptions when a screen leaves the tree.

### 5.4 Navigation (Stitch parity)

Fixed 4-tab bottom navigation:

1. Home
2. Pending
3. Reports
4. Settings

Shell rules:

- Use one persistent bottom bar on all primary tabs.
- Match Stitch compact cards with 12px–16px corner radius.
- Do not show user avatars.
- Do not show product thumbnail images.
- Mirror layouts for Arabic RTL and English LTR.

## 6. WebSocket event protocol

Transport: `WSS /ws` with JWT as `Authorization: Bearer <access_token>` on the handshake query or first message (see `API_CONTRACT.md`).

Client actions:

| Event | Purpose |
|-------|---------|
| `subscribe.workspace` | Join a workspace room |
| `unsubscribe.workspace` | Leave a workspace room |
| `ping` | Keepalive |

Server events:

| Event | Purpose |
|-------|---------|
| `order.created` | New pending or purchased order |
| `order.updated` | Order fields changed |
| `order.purchased` | Order moved to purchased |
| `order.deleted` | Order removed |
| `staple.created` | Staple added |
| `staple.updated` | Staple changed |
| `staple.deleted` | Staple removed |
| `workspace.updated` | Budget or metadata changed |
| `billing_cycle.renewed` | Staples copied for a new cycle |
| `pong` | Keepalive reply |

Envelope shape:

```json
{
  "event": "order.purchased",
  "workspace_id": "uuid",
  "billing_cycle": "2026-11",
  "occurred_at": "2026-11-29T20:00:00Z",
  "payload": {}
}
```

Fan-out rule: emit to every member subscribed to that `workspace_id`.

## 7. i18n (Arabic RTL / English LTR)

1. Default locales are `ar-EG` and `en-US`.
2. `easy_localization` loads JSON catalogs from `assets/translations`.
3. Arabic sets `TextDirection.rtl`. English sets `TextDirection.ltr`.
4. Persist the chosen locale on the user profile and locally.
5. Speech recognition language follows the active locale.

## 8. Theme (Light / Dark)

1. Define colors, spacing, and radii as `ThemeData` tokens only.
2. Support Light and Dark modes from Stitch.
3. Persist theme preference on the user and on device.
4. Card radius stays in the 12–16 logical pixel range.
5. Do not hardcode colors in feature widgets.

## 9. Local PostgreSQL — `docker-compose.yml` plan

Purpose: local development database only. Do not put application services in this compose file for this ticket.

Planned service:

```yaml
services:
  postgres:
    image: postgres:16-alpine
    container_name: myworkspace-postgres
    environment:
      POSTGRES_USER: myworkspace
      POSTGRES_PASSWORD: myworkspace
      POSTGRES_DB: myworkspace
    ports:
      - "5432:5432"
    volumes:
      - myworkspace_pg:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U myworkspace -d myworkspace"]
      interval: 5s
      timeout: 5s
      retries: 10

volumes:
  myworkspace_pg:
```

Runtime notes:

1. Apply `docs/DB_SCHEMA.sql` (or migrations derived from it) after the container is healthy.
2. Point the Go API at `postgres://myworkspace:myworkspace@localhost:5432/myworkspace?sslmode=disable`.
3. Keep credentials in local env files. Do not commit secrets.

## 10. Auth and security floor

1. Register and login issue access + refresh JWTs.
2. Protect REST and WebSocket routes with Bearer access tokens.
3. Hash passwords with a modern KDF (argon2id or bcrypt).
4. Store only hashed refresh tokens server-side if rotation is enabled.
5. Scope all workspace queries by membership.

## 11. Cron renewal flow

Daily job (timezone: workspace or deployment default, document in ops later):

1. Select recurring workspaces where `renewal_day` equals today's day-of-month.
2. Compute `billing_cycle` for the new month as `YYYY-MM`.
3. For each staple, insert a pending order if missing for that cycle.
4. Use a unique constraint to keep the copy idempotent.
5. Emit `billing_cycle.renewed` and refresh FCM as needed.

Day-of-month edge: for `renewal_day` 29–31, run on the last day of shorter months when the day does not exist.

## 12. Purchase and budget flow

1. Client calls purchase with `quantity` and `price`.
2. API sets `status = purchased`, stores amounts, and stamps `purchased_at`.
3. API adds `quantity * price` to workspace spent for the cycle.
4. Remaining budget = `budget_amount - spent_amount` for the cycle.
5. Item leaves Unified Pending Orders and appears under Purchased This Month.
6. Reports aggregate purchased totals by workspace and cycle.

## 13. Home vs Reports visibility

| Workspace type | On Home | In Reports |
|----------------|---------|------------|
| Recurring | Always (while member) | Always |
| One-time, current `active_month` | Yes | Yes |
| One-time, past `active_month` | No (auto-hidden) | Yes (permanent) |

## 14. Anti-scope for this ticket

Do not add in this ticket:

- Go or Flutter application source
- Real `docker-compose.yml` file outside this plan
- CI pipelines
- Production infra

## 15. Traceability

| Rule from issue | Where captured |
|-----------------|----------------|
| Recurring vs one-time | §4.4, §13, `DB_SCHEMA.sql` |
| Staples + idempotent renewal | §4.4, §11, `DB_SCHEMA.sql` |
| Single source pending orders | §2, `API_CONTRACT.md` |
| Purchase + budget + reports | §12, `API_CONTRACT.md` |
| Invite = full access | §4.4, `API_CONTRACT.md` |
| Stitch UI constraints | §5.4, §8 |
| Tech stack | §4.1, §5.1 |
