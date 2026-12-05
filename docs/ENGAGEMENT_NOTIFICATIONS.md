# Engagement notifications (Issue #33)

Budget alerts, weekly summaries, and new-order pushes on the `supabase` branch.

## Glossary

| Term | Meaning |
|------|---------|
| Billing period / cycle | `YYYY-MM` key used for spend: `COALESCE(workspaces.active_month, current UTC month)`. Recurring workspaces advance `active_month` on `renewal_day` via `run_daily_recurring_renewal`; one-time workspaces stay on their `active_month`. |
| Budget alert (80%) | First push when period spend ≥ 80% of `budget_amount` (budget must be &gt; 0). |
| Budget alert (exceeded) | Second push when period spend &gt; `budget_amount`. |
| Dedupe key | Unique outbox key such as `budget:{workspace_id}:{period}:80`, `budget:…:exceeded`, `new_order:{order_id}`, `weekly:{user_id}:{IYYY-Www}`. Inserts are idempotent (`ON CONFLICT DO NOTHING`). |
| Notification outbox | Server-only push queue (`notification_outbox`). Clients have **no** privileges/policies. |
| Notification preferences | Per-user toggles (`budget_alert`, `weekly_summary`, `new_order`) with RLS so users manage only their own row. |
| Worker secret | Shared secret (`NOTIFICATION_WORKER_SECRET`) that authenticates pg_net/cron → Edge Function calls. Stored in Edge Function secrets **and** Supabase Vault (`notification_worker_secret`). Never commit; never store in a GUC. |

## Current behavior (before / after)

**Before:** Only the manual `notify-shopping` Edge Function (custom workspace `alert_label`) and the legacy Go path’s shopping / pending-order FCM existed. No budget thresholds, no weekly digest, no per-type preferences in Supabase.

**After (Supabase path):**

1. Purchases recompute spend → outbox rows for 80% / exceeded (once per workspace period).
2. Inserting a pending order → `new_order` outbox row (author excluded; at drain time order must still be pending and recipients must still be members with the pref on).
3. Sunday 09:00 UTC cron enqueues one weekly summary per eligible user (pref on + FCM token).
4. Outbox INSERT trigger + every-2-minute cron call `process-notification-outbox` via `pg_net` when Vault + `pg_net` are configured.
5. Settings UI (en/ar) toggles the three types; locale comes from `profiles.locale`.

## Design decisions

1. **DB-side detection + outbox** — Triggers and SQL jobs write durable, deduped work. Edge Functions only send FCM.
2. **`pg_cron` + `pg_net` + Vault** — `invoke_notification_worker` (SECURITY DEFINER, `search_path` set, EXECUTE revoked from `PUBLIC`/`anon`/`authenticated`) reads `edge_functions_base_url` and `notification_worker_secret` from `vault.decrypted_secrets` via `_vault_secret`. Function names are allowlisted to the two workers. No DB GUCs.
3. **Workers: `verify_jwt = false` + constant-time `requireWorkerSecret`** — Gateway JWT would reject a non-JWT Bearer worker secret. Compare uses SHA-256 digests + fixed-length timing-safe equality. `notify-shopping` keeps user JWT.
4. **Shared FCM helper** — `_shared/fcm.ts` used by `notify-shopping` and the outbox worker.
5. **Preferences / membership / order state checked at send time.**
6. **Go / Dio fallback** still compiles; engagement pushes are Supabase-only.

## Owner deploy steps

### 1. Migrations

```bash
supabase link --project-ref <YOUR_PROJECT_REF>
supabase db push   # applies through 0007_engagement_notifications.sql
```

Enable extensions: **Database → Extensions** → `pg_cron`, `pg_net`, and `supabase_vault` (usually pre-enabled on hosted Supabase).

Re-run the cron scheduling block from `0007` if `pg_cron` was enabled after the first push.

### 2. Edge Functions

Worker functions authenticate with `NOTIFICATION_WORKER_SECRET`, not a user JWT — disable gateway JWT verification:

```bash
supabase functions deploy notify-shopping
supabase functions deploy process-notification-outbox --no-verify-jwt
supabase functions deploy send-weekly-summary --no-verify-jwt
supabase functions deploy delete-account
```

`supabase/config.toml` sets `verify_jwt = false` for those two workers for local/CLI consistency.

### 3. Secrets (never commit)

```bash
supabase secrets set FIREBASE_SERVICE_ACCOUNT_JSON='{"type":"service_account",...}'
supabase secrets set NOTIFICATION_WORKER_SECRET='<long-random-string>'
```

### 4. Vault secrets for pg_net dispatch

In the SQL editor as a privileged role (postgres). Do **not** use `ALTER DATABASE … SET app.settings.*` for these values.

```sql
-- Base URL for Edge Functions (no trailing path beyond /functions/v1)
SELECT vault.create_secret(
  'https://<PROJECT_REF>.supabase.co/functions/v1',
  'edge_functions_base_url',
  'Bayt engagement Edge Functions base URL'
);

-- Must match NOTIFICATION_WORKER_SECRET exactly
SELECT vault.create_secret(
  '<same value as NOTIFICATION_WORKER_SECRET>',
  'notification_worker_secret',
  'Bayt engagement worker Bearer secret'
);
```

To rotate later, create/update the same names again (or update via Vault UI) and redeploy the Edge secret.

Smoke-test:

```sql
SELECT public.run_weekly_summary_job();
-- or
SELECT public.dispatch_pending_notifications();
```

Optional HTTP smoke test (same Bearer the cron path uses):

```bash
curl -X POST "https://<PROJECT_REF>.supabase.co/functions/v1/send-weekly-summary" \
  -H "Authorization: Bearer <NOTIFICATION_WORKER_SECRET>" \
  -H "Content-Type: application/json" \
  -d '{}'

curl -X POST "https://<PROJECT_REF>.supabase.co/functions/v1/process-notification-outbox" \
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
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/notification_worker_config_test.sql

# Deno helpers
deno test supabase/functions/_shared/messages_test.ts
deno test supabase/functions/_shared/workerAuth_test.ts --allow-env

# Mobile
cd mobile && flutter analyze && flutter test

# Legacy Go
cd backend && go test ./...
```
