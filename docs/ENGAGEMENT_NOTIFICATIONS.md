# Engagement notifications (Issue #33)

Budget alerts, weekly summaries, and new-order pushes on the `supabase` branch.

## Glossary

| Term | Meaning |
|------|---------|
| Billing period / cycle | `YYYY-MM` key used for spend: `COALESCE(workspaces.active_month, current UTC month)`. Recurring workspaces advance `active_month` on `renewal_day` via `run_daily_recurring_renewal`; one-time workspaces stay on their `active_month`. |
| Budget alert (80%) | First push when period spend ≥ 80% of `budget_amount` (budget must be &gt; 0). |
| Budget alert (exceeded) | Second push when period spend &gt; `budget_amount`. |
| Dedupe key | Unique outbox key such as `budget:{workspace_id}:{period}:80`, `budget:…:exceeded`, `new_order:{order_id}`, `weekly:{user_id}:{IYYY-Www}`. Inserts are idempotent (`ON CONFLICT DO NOTHING`). |
| Notification outbox | Server-only queue (`notification_outbox`). Clients have **no** privileges/policies. |
| Notification preferences | Per-user toggles (`budget_alert`, `weekly_summary`, `new_order`) with RLS so users manage only their own row. |
| Worker secret | Shared secret (`NOTIFICATION_WORKER_SECRET`) that authenticates pg_net/cron → Edge Function calls. Never commit it. |

## Current behavior (before / after)

**Before:** Only the manual `notify-shopping` Edge Function (custom workspace `alert_label`) and the legacy Go path’s shopping / pending-order FCM existed. No budget thresholds, no weekly digest, no per-type preferences in Supabase.

**After (Supabase path):**

1. Purchases recompute spend → outbox rows for 80% / exceeded (once per workspace period).
2. Inserting a pending order → `new_order` outbox row (author excluded at send time).
3. Sunday 09:00 UTC cron enqueues one weekly summary per eligible user (pref on + FCM token).
4. Outbox INSERT trigger + every-2-minute cron call `process-notification-outbox` via `pg_net` when configured.
5. Settings UI (en/ar) toggles the three types; locale comes from `profiles.locale`.

## Design decisions

1. **DB-side detection + outbox** — Triggers and SQL jobs write durable, deduped work. Edge Functions only send FCM. Survives function downtime; reprocessing is safe.
2. **`pg_net` + GUCs (not committed secrets)** — `invoke_notification_worker` POSTs to Edge Functions with `Authorization: Bearer <secret>`. If `pg_net` or GUCs are missing, enqueue still works; cron/manual invoke can catch up.
3. **Shared FCM helper** — `supabase/functions/_shared/fcm.ts` is used by `notify-shopping` and `process-notification-outbox`. Firebase JSON stays server-side only.
4. **Preferences checked at send time** — Membership, FCM token, locale, and toggles are re-read when processing the outbox so stale queue rows respect current prefs.
5. **Go / Dio fallback** — Legacy API may still compile and keep its older shopping / new-order FCM. It does **not** implement budget alerts, weekly summaries, outbox dedupe, or Supabase preference RLS. Documented as out of scope for the Dio path; Flutter falls back to an in-memory prefs store when Supabase dart-defines are unset.

## Owner deploy steps

### 1. Migrations

```bash
supabase link --project-ref <YOUR_PROJECT_REF>
supabase db push   # applies through 0007_engagement_notifications.sql
```

Enable extensions if needed: **Database → Extensions** → `pg_cron`, `pg_net`.

Re-run the cron scheduling block from `0007` (or the whole migration) if `pg_cron` was enabled after the first push.

### 2. Edge Functions

```bash
supabase functions deploy notify-shopping
supabase functions deploy process-notification-outbox
supabase functions deploy send-weekly-summary
supabase functions deploy delete-account
```

### 3. Secrets (never commit)

```bash
# Existing FCM service account JSON (single-line)
supabase secrets set FIREBASE_SERVICE_ACCOUNT_JSON='{"type":"service_account",...}'

# Shared worker secret for cron / pg_net → Edge Functions
supabase secrets set NOTIFICATION_WORKER_SECRET='<long-random-string>'
```

### 4. Database GUCs for pg_net dispatch

In the SQL editor (use your project URL; do not commit the secret):

```sql
ALTER DATABASE postgres SET app.settings.edge_functions_base_url =
  'https://<PROJECT_REF>.supabase.co/functions/v1';
ALTER DATABASE postgres SET app.settings.notification_worker_secret =
  '<same value as NOTIFICATION_WORKER_SECRET>';
```

Reconnect sessions (or restart the pooler) so GUCs are visible. Smoke-test:

```sql
SELECT public.run_weekly_summary_job();
-- or
SELECT public.dispatch_pending_notifications();
```

Optional HTTP smoke test:

```bash
curl -X POST "https://<PROJECT_REF>.supabase.co/functions/v1/send-weekly-summary" \
  -H "Authorization: Bearer <NOTIFICATION_WORKER_SECRET>" \
  -H "Content-Type: application/json" \
  -d '{}'
```

### 5. Flutter

No new dart-defines. Users set language in Settings (`profiles.locale`); alert-type toggles write `notification_preferences`.

## Tests

```bash
# SQL (local Postgres 16 + auth stub)
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/engagement_notifications_test.sql

# Deno pure helpers
deno test supabase/functions/_shared/messages_test.ts

# Mobile
cd mobile && flutter analyze && flutter test

# Legacy Go
cd backend && go test ./...
```
