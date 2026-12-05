# Supabase & Firebase FCM Setup Guide

This guide covers the `supabase` branch: database migrations, `pg_cron`, Edge Functions, Flutter dart-defines, on-device report export, RLS audit notes, and iOS App Store CI.

---

## 1. Apply Database Migrations

Migrations live in `supabase/migrations/`:

1. `0001_schema_and_rls.sql` — Tables, auth profile trigger, and strict Row-Level Security (RLS) policies.
2. `0002_rpc_and_cron.sql` — RPC functions (`create_workspace_with_member`, `join_workspace_by_code`, `purchase_order`, `get_reports_summary`, `get_consumption_report`, monthly budget renewal) and `pg_cron` schedule.
3. `0003_rls_hardening_and_grants.sql` — FORCE RLS, explicit `authenticated` / `service_role` grants, and RPC lockdown (Issue #22 audit).
4. `0004_workspace_alert_label.sql` — Optional per-workspace `alert_label` for the custom notify button / FCM body.

### Option A: Supabase CLI (Recommended)

```bash
supabase link --project-ref <YOUR_PROJECT_REF>
supabase db push
```

### Option B: Supabase Dashboard SQL Editor

1. Open your project in the [Supabase Dashboard](https://supabase.com/dashboard).
2. Navigate to **SQL Editor**.
3. Run each migration file in order (`0001` → `0002` → `0003`).

### Local SQL tests (Postgres 16)

```bash
# Create a throwaway database, apply migrations + auth stubs, run tests.
createdb myworkspace_supabase_test
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/0001_schema_and_rls.sql
# …see scripts notes in PR / README for the minimal auth.users stub used by tests
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rls_smoke_test.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rpc_and_cron_test.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rls_idor_hardening_test.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/alert_label_rls_test.sql
```

---

## 2. Enable `pg_cron` Extension

Monthly recurring budget renewal relies on `pg_cron`:

1. In the Supabase Dashboard, go to **Database → Extensions**.
2. Search for `pg_cron` and enable it.
3. Re-run the cron schedule statement from `0002_rpc_and_cron.sql` if the migration was applied before `pg_cron` was enabled.

---

## 3. Configure Secrets & Deploy Edge Functions

The Edge Functions live in `supabase/functions/`:

- `notify-shopping` — Sends FCM HTTP v1 push notifications to other members of the caller's workspace using that workspace's custom `alert_label` (membership verified server-side).
- `delete-account` — Permanently deletes the authenticated user from `auth.users` (cascading `profiles` and `workspace_members`), satisfying Apple App Store Guideline 5.1.1(v).

### 3.1 Create a Firebase Service Account Key

1. Open [Firebase Console](https://console.firebase.google.com/) → **Project Settings → Service accounts**.
2. Click **Generate new private key** to download the JSON file.
3. **Never commit this file to Git.**

### 3.2 Set the Secret in Supabase

Pass the single-line JSON string as a Supabase Edge Function secret:

```bash
supabase secrets set FIREBASE_SERVICE_ACCOUNT_JSON='{"type":"service_account","project_id":"...","private_key":"-----BEGIN PRIVATE KEY-----\n...\n-----END PRIVATE KEY-----\n","client_email":"..."}'
```

> **Note:** If `FIREBASE_SERVICE_ACCOUNT_JSON` is not set, `notify-shopping` degrades gracefully and returns `200 { "sent": 0, "skipped": "FIREBASE_NOT_CONFIGURED" }`.

### 3.3 Deploy the Edge Functions

```bash
supabase functions deploy notify-shopping
supabase functions deploy delete-account
```

---

## 4. Flutter app on the `supabase` branch

From `mobile/`:

```bash
flutter pub get

flutter run \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY
```

When both defines are set, `main.dart` initializes Supabase and Riverpod providers select:

| Area | Supabase configured | Fallback |
|------|---------------------|----------|
| Auth | `SupabaseAuthRepository` | Dio `AuthRepositoryImpl` |
| Shopping + Realtime | `SupabaseShoppingRepository` + Realtime | Dio + `WsClient` |
| Reports | `SupabaseReportsRepository` (RPCs) | Dio summary/consumption |
| PDF / Excel export | On-device (`pdf` + `excel`, IBM Plex Sans Arabic) | Same on-device path |

Release / CI builds should pass the same dart-defines (see `.github/workflows/ios-build.yml`).

### On-device export

- PDF: `pdf` package with embedded `assets/fonts/IBMPlexSansArabic-*.ttf` and RTL layout when the profile locale starts with `ar`.
- Excel: `excel` package, sheet `Summary`, columns `Workspace, Type, Billing Cycle, Budget, Spent, Order Count`.
  (`dependency_overrides` pin `archive`/`image`/`equatable` so `excel` resolves next to `pdf`.)
- Share: temp file via `path_provider`, then `share_plus`.

---

## 5. Configure Firebase in the Flutter Mobile App

> **Important:** Do **not** commit `GoogleService-Info.plist` or `google-services.json` to version control if they contain production project credentials. The app's `PushNotificationService` degrades gracefully to a no-op when these files are absent (e.g., in CI or unit tests).

### 5.1 Android (`google-services.json`)

1. In Firebase Console, add an Android app matching your Android application ID.
2. Download `google-services.json` and place it at:
   ```text
   mobile/android/app/google-services.json
   ```

### 5.2 iOS (`GoogleService-Info.plist` & Apple APNs)

1. In Firebase Console, add an iOS app matching your iOS bundle identifier (`com.myworkspace.myWorkspace`).
2. Download `GoogleService-Info.plist` and place it at:
   ```text
   mobile/ios/Runner/GoogleService-Info.plist
   ```
3. Configure Apple Push Notification service (APNs) for iOS delivery:
   - In [Apple Developer Portal](https://developer.apple.com/account/resources/authkeys/list), create an **APNs Auth Key (`.p8`)** and note your **Key ID** and **Team ID**.
   - In Firebase Console → **Project Settings → Cloud Messaging → Apple app configuration**, upload the `.p8` key and enter the Key ID and Team ID.
   - In Xcode (`mobile/ios/Runner.xcworkspace`), enable **Push Notifications** and **Background Modes → Remote notifications** under **Signing & Capabilities**.

---

## 6. Security / RLS Audit (Issue #22)

### Findings & remediations

| Finding | Severity | Remediation |
|---------|----------|-------------|
| Tables/RPCs had no explicit `GRANT`s for `authenticated` | High (PostgREST) | `0003_rls_hardening_and_grants.sql` |
| `FORCE ROW LEVEL SECURITY` unset (table owner bypass) | Medium | `ALTER TABLE … FORCE ROW LEVEL SECURITY` in `0003` |
| Client RPCs executable via `PUBLIC` | Medium | `REVOKE` from `PUBLIC`/`anon`; `GRANT` to `authenticated` + `service_role` |
| Internal helpers (`_build_workspace_json`, `run_daily_recurring_renewal`) callable by API roles | Medium | Explicit `REVOKE` from `authenticated`/`anon` |
| Smoke tests covered SELECT + INSERT IDOR only | Coverage gap | `supabase/tests/rls_idor_hardening_test.sql` (UPDATE/DELETE + report IDOR) |

### Accepted product behaviors (not changed)

- Any workspace **member** may `UPDATE`/`DELETE` the workspace (not creator-only).
- Live two-account QA on a hosted Supabase project remains a **manual** owner step (SQL tests simulate JWT `sub` claims).

### Translation / theme QA

- `en-US` / `ar-EG` key parity is asserted by `mobile/test/features/reports/translation_parity_test.dart`.
- Light and Dark `ThemeData` are both defined in `AppTheme`.

---

## 7. iOS App Store CI (Windows-friendly)

Use `.github/workflows/ios-build.yml` on `macos-latest` runners. Configure the secrets listed in that file's header (certificate `.p12`, provisioning profile, App Store Connect API key — **by secret name only**).

**Triggers (CI-safe):** `workflow_dispatch` (manual) and pushes of tags matching `ios-v*` only. It does **not** run on ordinary pushes/PRs to `supabase` or `main`. If Apple secrets are missing when it does run, signing/build steps are skipped with a notice instead of failing the job.

Manual owner steps:

1. Apple Developer Program membership + App Store Connect app record.
2. Create iOS Distribution certificate + App Store provisioning profile for `com.myworkspace.myWorkspace`.
3. Base64-encode the `.p12` and `.mobileprovision` into GitHub Actions secrets.
4. Create an App Store Connect API key (`.p8`) for optional TestFlight upload.
5. Set `SUPABASE_URL` / `SUPABASE_ANON_KEY` secrets for release dart-defines.
6. Run **Actions → iOS Build** → `workflow_dispatch` (optionally tick Upload to TestFlight).
