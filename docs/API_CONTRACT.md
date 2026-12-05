# API Contract — My Workspace

**Ticket:** maelghamrawy/my-workspace#1  
**Base URL (local):** `http://localhost:8080/v1`  
**WebSocket URL (local):** `ws://localhost:8080/v1/ws`  
**Auth:** `Authorization: Bearer <access_token>` on all protected routes

Companion files: `ARCHITECTURE.md`, `DB_SCHEMA.sql`.

## 1. Conventions

1. JSON request and response bodies use `Content-Type: application/json`.
2. Timestamps use RFC 3339 UTC.
3. Money uses decimal strings with two places (example `"12.50"`).
4. Quantities use decimal strings (example `"1.000"`).
5. IDs are UUID strings.
6. `billing_cycle` and `active_month` use `YYYY-MM`.
7. Errors use this envelope:

```json
{
  "error": {
    "code": "validation_failed",
    "message": "renewal_day is required for recurring workspaces",
    "details": {}
  }
}
```

### 1.1 HTTP status map

| Status | When |
|--------|------|
| 200 | Read or update succeeded |
| 201 | Create succeeded |
| 204 | Delete succeeded |
| 400 | Validation failed |
| 401 | Missing or invalid token |
| 403 | Not a workspace member |
| 404 | Resource missing |
| 409 | Conflict (duplicate email, invite, staple cycle) |

### 1.2 Auth header

```http
Authorization: Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...
```

## 2. Shared resource shapes

### User

```json
{
  "id": "11111111-1111-1111-1111-111111111111",
  "email": "sam@example.com",
  "display_name": "Sam",
  "locale": "en-US",
  "theme": "system",
  "created_at": "2026-11-01T10:00:00Z"
}
```

### Workspace

```json
{
  "id": "22222222-2222-2222-2222-222222222222",
  "name": "Groceries",
  "type": "recurring",
  "renewal_day": 1,
  "active_month": null,
  "budget_amount": "500.00",
  "spent_amount": "120.00",
  "remaining_budget": "380.00",
  "invite_code": "HOME7K",
  "billing_cycle": "2026-11",
  "created_at": "2026-11-01T10:00:00Z"
}
```

Notes:

- `spent_amount` and `remaining_budget` are for the current `billing_cycle`.
- One-time workspaces set `type = "one_time"`, `active_month = "YYYY-MM"`, and `renewal_day = null`.

### Staple

```json
{
  "id": "33333333-3333-3333-3333-333333333333",
  "workspace_id": "22222222-2222-2222-2222-222222222222",
  "name": "Milk",
  "default_qty": "1.000",
  "notes": null,
  "created_at": "2026-11-01T10:05:00Z"
}
```

### Order

```json
{
  "id": "44444444-4444-4444-4444-444444444444",
  "workspace_id": "22222222-2222-2222-2222-222222222222",
  "workspace_name": "Groceries",
  "staple_id": "33333333-3333-3333-3333-333333333333",
  "name": "Milk",
  "status": "pending",
  "billing_cycle": "2026-11",
  "quantity": null,
  "price": null,
  "created_by": "11111111-1111-1111-1111-111111111111",
  "purchased_by": null,
  "purchased_at": null,
  "created_at": "2026-11-01T10:10:00Z"
}
```

## 3. Auth

### POST `/auth/register`

Auth: none

Request:

```json
{
  "email": "sam@example.com",
  "password": "correct-horse-battery",
  "display_name": "Sam",
  "locale": "en-US",
  "theme": "system"
}
```

Notes:

1. `display_name` is **optional**. Omit it (or send `""`) to register with an empty name; the mobile Name Setup screen then calls `PATCH /me`.
2. When provided and non-empty, `display_name` must be 1–80 characters after trim.
3. `locale` defaults to `en-US` when omitted; `theme` defaults to `system`.

Response `201`:

```json
{
  "user": { "id": "...", "email": "sam@example.com", "display_name": "", "locale": "en-US", "theme": "system", "created_at": "..." },
  "access_token": "<jwt>",
  "refresh_token": "<jwt>",
  "expires_in": 3600
}
```

### POST `/auth/login`

Auth: none

Request:

```json
{
  "email": "sam@example.com",
  "password": "correct-horse-battery"
}
```

Response `200`: same token envelope as register.

### POST `/auth/refresh`

Auth: none

Request:

```json
{
  "refresh_token": "<jwt>"
}
```

Response `200`:

```json
{
  "access_token": "<jwt>",
  "refresh_token": "<jwt>",
  "expires_in": 3600
}
```

### GET `/me`

Auth: required

Response `200`: `User` object.

### PATCH `/me`

Auth: required

Request (all fields optional):

```json
{
  "display_name": "Samira",
  "locale": "ar-EG",
  "theme": "dark",
  "fcm_token": "fcm-device-token"
}
```

Response `200`: `User` object.

## 4. Workspaces

### GET `/workspaces`

Auth: required

Query:

| Param | Meaning |
|-------|---------|
| `view` | `home` (default) or `reports` |

Rules:

1. `view=home` returns recurring workspaces plus one-time workspaces whose `active_month` equals the current month.
2. `view=reports` returns every workspace the user belongs to, including ended one-time workspaces.

Response `200`:

```json
{
  "items": [ { "id": "...", "name": "Groceries", "type": "recurring" } ]
}
```

### POST `/workspaces`

Auth: required

Recurring request:

```json
{
  "name": "Groceries",
  "type": "recurring",
  "renewal_day": 1,
  "budget_amount": "500.00",
  "alert_label": "I'm at the supermarket"
}
```

One-time request:

```json
{
  "name": "November Party",
  "type": "one_time",
  "active_month": "2026-11",
  "budget_amount": "200.00",
  "alert_label": null
}
```

`alert_label` is optional (max 60 chars, trimmed). Null/omitted hides the in-app alert button.

Response `201`: `Workspace` (includes generated `invite_code`). Creator becomes a member.

### GET `/workspaces/{workspace_id}`

Auth: required (member)

Response `200`: `Workspace` plus summary:

```json
{
  "id": "...",
  "name": "Groceries",
  "type": "recurring",
  "renewal_day": 1,
  "active_month": null,
  "alert_label": "I'm at the supermarket",
  "budget_amount": "500.00",
  "spent_amount": "120.00",
  "remaining_budget": "380.00",
  "invite_code": "HOME7K",
  "billing_cycle": "2026-11",
  "pending_count": 3,
  "purchased_count": 5,
  "created_at": "..."
}
```

### PATCH `/workspaces/{workspace_id}`

Auth: required (member)

Request (optional fields):

```json
{
  "name": "Home Groceries",
  "budget_amount": "600.00",
  "renewal_day": 2
}
```

Rules:

1. Do not change `type` after create.
2. Recurring updates may change `renewal_day` and `budget_amount`.
3. One-time updates may change `budget_amount` only for metadata edits in v1.

Response `200`: `Workspace`. Broadcasts `workspace.updated` on the WebSocket hub.

### DELETE `/workspaces/{workspace_id}`

Auth: required (member)

Response `204`. Removes the workspace and cascading members / orders / staples.

### POST `/workspaces/join`

Auth: required

Request:

```json
{
  "invite_code": "HOME7K"
}
```

Response `200`: `Workspace`. Member receives full read/write/edit/purchase rights.

### GET `/workspaces/{workspace_id}/members`

Auth: required (member)

Response `200`:

```json
{
  "items": [
    {
      "user_id": "11111111-1111-1111-1111-111111111111",
      "display_name": "Sam",
      "joined_at": "2026-11-01T10:00:00Z"
    }
  ]
}
```

No avatars in this payload.

## 5. Staples (recurring only)

### GET `/workspaces/{workspace_id}/staples`

Auth: required (member)

Response `200`: `{ "items": [ Staple ] }`  
Error `400` if workspace is one-time.

### POST `/workspaces/{workspace_id}/staples`

Auth: required (member)

Request:

```json
{
  "name": "Milk",
  "default_qty": "1.000",
  "notes": null
}
```

Response `201`: `Staple`.

### PATCH `/workspaces/{workspace_id}/staples/{staple_id}`

Auth: required (member)

Request:

```json
{
  "name": "Fresh milk",
  "default_qty": "2.000",
  "notes": "Full fat"
}
```

Response `200`: `Staple`.

### DELETE `/workspaces/{workspace_id}/staples/{staple_id}`

Auth: required (member)

Response `204`.

## 6. Orders

### GET `/workspaces/{workspace_id}/orders`

Auth: required (member)

Query:

| Param | Meaning |
|-------|---------|
| `billing_cycle` | Default = current cycle |
| `status` | `pending`, `purchased`, or omit for both |

Response `200`:

```json
{
  "billing_cycle": "2026-11",
  "items": [ { "id": "...", "name": "Milk", "status": "pending" } ]
}
```

UI mapping:

1. Pending rows feed Workspace Details pending list.
2. Purchased rows feed collapsible Purchased This Month.

### GET `/orders/pending`

Auth: required

Unified Pending Orders across all member workspaces.

Query:

| Param | Meaning |
|-------|---------|
| `billing_cycle` | Optional filter. Default = current month |

Response `200`:

```json
{
  "items": [
    {
      "id": "...",
      "workspace_id": "...",
      "workspace_name": "Groceries",
      "name": "Milk",
      "status": "pending",
      "billing_cycle": "2026-11"
    }
  ]
}
```

Single source of truth: creating a pending order makes it visible here and in workspace detail without a second write.

### POST `/workspaces/{workspace_id}/orders`

Auth: required (member)

Request:

```json
{
  "name": "Bread",
  "billing_cycle": "2026-11"
}
```

Optional speech clients send the same body after voice capture.

Response `201`: `Order` with `status = "pending"`.

### PATCH `/workspaces/{workspace_id}/orders/{order_id}`

Auth: required (member)

Request (pending orders only):

```json
{
  "name": "Whole wheat bread"
}
```

Response `200`: `Order`.

### POST `/workspaces/{workspace_id}/orders/{order_id}/purchase`

Auth: required (member)

Request:

```json
{
  "quantity": "1.000",
  "price": "12.50"
}
```

Effects:

1. Set `status = purchased`.
2. Store `quantity`, `price`, `purchased_by`, `purchased_at`.
3. Add `quantity * price` to cycle spend.
4. Remove the item from Unified Pending Orders.
5. Show the item under Purchased This Month.
6. Emit `order.purchased` on WebSocket.

Response `200`:

```json
{
  "order": { "id": "...", "status": "purchased", "quantity": "1.000", "price": "12.50" },
  "workspace": {
    "id": "...",
    "spent_amount": "132.50",
    "remaining_budget": "367.50",
    "billing_cycle": "2026-11"
  }
}
```

### DELETE `/workspaces/{workspace_id}/orders/{order_id}`

Auth: required (member)

Rules:

1. Pending deletes are allowed.
2. Purchased deletes are rejected with `409` in v1 to protect reports.

Response `204`.

## 7. Reports

### GET `/reports/summary`

Auth: required

Query:

| Param | Required | Meaning |
|-------|----------|---------|
| `from` | no | Start `YYYY-MM` |
| `to` | no | End `YYYY-MM` |

Response `200`:

```json
{
  "from": "2026-01",
  "to": "2026-11",
  "workspaces": [
    {
      "workspace_id": "...",
      "workspace_name": "Groceries",
      "type": "recurring",
      "cycles": [
        {
          "billing_cycle": "2026-11",
          "budget_amount": "500.00",
          "spent_amount": "132.50",
          "order_count": 8
        }
      ]
    }
  ]
}
```

Includes ended one-time workspaces.

### GET `/reports/consumption`

Auth: required

Query:

| Param | Required | Meaning |
|-------|----------|---------|
| `billing_cycle` | no | Target `YYYY-MM` (defaults to the current cycle) |

Response `200`:

```json
{
  "billing_cycle": "2026-11",
  "items": [
    {
      "name": "Milk",
      "total_quantity": "4.000",
      "purchase_count": 3,
      "total_spent": "37.50"
    }
  ]
}
```

### GET `/reports/export.pdf`

Auth: required

Query: `from`, `to` (`YYYY-MM`, optional; same defaults as summary).

Response `200`: `application/pdf` binary with `Content-Disposition: attachment; filename="report-{from}-{to}.pdf"`.

### GET `/reports/export.xlsx`

Auth: required

Query: `from`, `to` (`YYYY-MM`, optional).

Response `200`: XLSX binary (`application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`) with matching `Content-Disposition`.

### POST `/workspaces/{workspace_id}/notify-shopping`

Auth: required (member)

Request body: `{}` (or empty).

Response `200`:

```json
{ "status": "ok" }
```

Sends an FCM push to other members of that workspace when a device token is registered. The notification title is the workspace name; the body is `{sender}: {alert_label}` from the workspace row. Returns validation error when `alert_label` is null/empty.

## 8. WebSocket

### Connect

```text
GET /v1/ws?access_token=<jwt>
Upgrade: websocket
```

Servers may also accept the Bearer header during the upgrade when the client stack supports it.

### Client → server

Subscribe:

```json
{
  "event": "subscribe.workspace",
  "workspace_id": "22222222-2222-2222-2222-222222222222"
}
```

Unsubscribe:

```json
{
  "event": "unsubscribe.workspace",
  "workspace_id": "22222222-2222-2222-2222-222222222222"
}
```

Ping:

```json
{ "event": "ping" }
```

### Server → client

Common envelope:

```json
{
  "event": "order.created",
  "workspace_id": "22222222-2222-2222-2222-222222222222",
  "billing_cycle": "2026-11",
  "occurred_at": "2026-11-29T20:00:00Z",
  "payload": {}
}
```

| Event | Payload |
|-------|---------|
| `order.created` | `Order` |
| `order.updated` | `Order` |
| `order.purchased` | `{ "order": Order, "spent_amount": "...", "remaining_budget": "..." }` |
| `order.deleted` | `{ "order_id": "..." }` |
| `staple.created` | `Staple` |
| `staple.updated` | `Staple` |
| `staple.deleted` | `{ "staple_id": "..." }` |
| `workspace.updated` | `Workspace` |
| `billing_cycle.renewed` | `{ "billing_cycle": "YYYY-MM", "created_order_ids": ["..."] }` |
| `pong` | `{}` |

Mobile sync rule: after any order or staple event, refresh the affected workspace detail and the Unified Pending list.

## 9. Idempotent staple renewal (system)

Internal worker endpoint is not public. Contract for implementers:

1. Input: recurring `workspace_id`, target `billing_cycle`.
2. For each staple, insert pending order named from the staple.
3. On unique conflict for `(workspace_id, staple_id, billing_cycle)`, skip.
4. Broadcast `billing_cycle.renewed`.

## 10. Screen-to-API map (Stitch)

| Screen / modal | API |
|----------------|-----|
| Login / Register | `/auth/login`, `/auth/register` |
| Home tab | `GET /workspaces?view=home` |
| Create workspace modal | `POST /workspaces` |
| Join via invite modal | `POST /workspaces/join` |
| Workspace details | `GET /workspaces/{id}`, orders + staples GETs |
| Add order / speech add | `POST /workspaces/{id}/orders` |
| Purchase modal | `POST .../orders/{id}/purchase` |
| Pending tab | `GET /orders/pending` |
| Reports tab | `GET /reports/summary` |
| Settings tab | `GET/PATCH /me` |

UI constraints remain: 4-tab bar, 12–16 radius cards, no avatars, no product thumbnails.

## 11. Consistency checklist

| Business rule | API behavior |
|---------------|--------------|
| Recurring vs one-time | Enforced on `POST /workspaces` |
| Staples recurring only | Staple routes return `400` on one-time |
| Pending is single source | One create feeds detail + unified pending |
| Purchase updates budget | Purchase response returns new spent/remaining |
| Invite = full access | Join adds membership with no role field |
| Ended one-time hidden on Home | `view=home` filter |
| Ended one-time kept in Reports | `view=reports` and `/reports/summary` |
