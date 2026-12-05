# Supabase & Firebase FCM Setup Guide

This guide covers the `supabase` branch: database migrations, `pg_cron`, Edge Functions, Flutter dart-defines, on-device report export, RLS audit notes, and iOS App Store CI.

---

## 1. Apply Database Migrations

Migrations live in `supabase/migrations/`:

1. `0001_schema_and_rls.sql` — Tables, auth profile trigger, and strict Row-Level Security (RLS) policies.
2. `0002_rpc_and_cron.sql` — RPC functions (`create_workspace_with_member`, `join_workspace_by_code`, `purchase_order`, `get_reports_summary`, `get_consumption_report`, monthly budget renewal) and `pg_cron` schedule.
3. `0003_rls_hardening_and_grants.sql` — FORCE RLS, explicit `authenticated` / `service_role` grants, and RPC lockdown (Issue #22 audit).
4. `0004_workspace_alert_label.sql` — Optional per-workspace `alert_label` for the custom notify button / FCM body.
5. `0005_invite_token.sql` — Unguessable `invite_token` + `join_workspace_by_token` for deep-link invites (typed `invite_code` unchanged).
6. `0006_rotate_invite_token.sql` — Member-only `rotate_invite_token` to invalidate prior deep links.
7. `0007_engagement_notifications.sql` — Budget / weekly / new-order outbox, preferences RLS, pg_cron + pg_net dispatch (Issue #33). See [`docs/ENGAGEMENT_NOTIFICATIONS.md`](ENGAGEMENT_NOTIFICATIONS.md).
8. `0008_notification_worker_config.sql` — Private worker URL/secret config (not a readable GUC) + function-name allowlist.

### Option A: Supabase CLI (Recommended)

```bash
supabase link --project-ref <YOUR_PROJECT_REF>
supabase db push
```

### Option B: Supabase Dashboard SQL Editor

1. Open your project in the [Supabase Dashboard](https://supabase.com/dashboard).
2. Navigate to **SQL Editor**.
3. Run each migration file in order (`0001` → `0008`).

### Local SQL tests (Postgres 16)

```bash
# Create a throwaway database, apply migrations + auth stubs, run tests.
createdb myworkspace_supabase_test
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/auth_stub.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/migrations/0001_schema_and_rls.sql
# …apply 0002–0008 in order…
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rls_smoke_test.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rpc_and_cron_test.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rls_idor_hardening_test.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/alert_label_rls_test.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/invite_token_join_test.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rotate_invite_token_test.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/engagement_notifications_test.sql
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/notification_worker_config_test.sql
```

Invite deep links / WhatsApp share / owner hosting steps: [`docs/INVITE_LINKS.md`](INVITE_LINKS.md).

---

## 2. Enable `pg_cron` / `pg_net` Extensions

Monthly recurring budget renewal and engagement notification dispatch rely on:

1. In the Supabase Dashboard, go to **Database → Extensions**.
2. Enable `pg_cron` and `pg_net`.
3. Re-run the cron schedule statements from `0002_rpc_and_cron.sql` / `0007_engagement_notifications.sql` if migrations were applied before the extensions were enabled.

Owner GUC + secret steps for engagement pushes: [`docs/ENGAGEMENT_NOTIFICATIONS.md`](ENGAGEMENT_NOTIFICATIONS.md).

---

## 3. Configure Secrets & Deploy Edge Functions

The Edge Functions live in `supabase/functions/`:

- `notify-shopping` — Sends FCM HTTP v1 push notifications to other members of the caller's workspace using that workspace's custom `alert_label` (membership verified server-side). Uses shared `_shared/fcm.ts`.
- `process-notification-outbox` — Worker that drains `notification_outbox` (budget / new-order / weekly) with `NOTIFICATION_WORKER_SECRET`.
- `send-weekly-summary` — Optional HTTP entry for `run_weekly_summary_job()` (cron is preferred).
- `delete-account` — Permanently deletes the authenticated user from `auth.users` (cascading `profiles` and `workspace_members`), satisfying Apple App Store Guideline 5.1.1(v).

### 3.1 Create a Firebase Service Account Key

1. Open [Firebase Console](https://console.firebase.google.com/) → **Project Settings → Service accounts**.
2. Click **Generate new private key** to download the JSON file.
3. **Never commit this file to Git.**

### 3.2 Set the Secret in Supabase

Pass the single-line JSON string as a Supabase Edge Function secret:

```bash
supabase secrets set FIREBASE_SERVICE_ACCOUNT_JSON='{"type":"service_account","project_id":"...","private_key":"-----BEGIN PRIVATE KEY-----\n...\n-----END PRIVATE KEY-----\n","client_email":"..."}'
supabase secrets set NOTIFICATION_WORKER_SECRET='<long-random-string>'
```

> **Note:** If `FIREBASE_SERVICE_ACCOUNT_JSON` is not set, `notify-shopping` / outbox processing degrade gracefully (`skipped: FIREBASE_NOT_CONFIGURED`). Never commit secrets.

### 3.3 Deploy the Edge Functions

```bash
supabase functions deploy notify-shopping
supabase functions deploy process-notification-outbox --no-verify-jwt
supabase functions deploy send-weekly-summary --no-verify-jwt
supabase functions deploy delete-account
```

Worker auth uses `NOTIFICATION_WORKER_SECRET` (not a user JWT). See [`docs/ENGAGEMENT_NOTIFICATIONS.md`](ENGAGEMENT_NOTIFICATIONS.md) for `private.set_notification_worker_config`.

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

> **Important:** Do **not** commit `GoogleService-Info.plist` or `google-services.json` to version control. Both paths are listed in `mobile/.gitignore`. The app's `PushNotificationService` degrades gracefully to a no-op when these files are absent (e.g., in CI or unit tests).

### 5.1 Android (`google-services.json`)

1. In Firebase Console, add an Android app matching your Android application ID.
2. Download `google-services.json` and place it at:
   ```text
   mobile/android/app/google-services.json
   ```
3. Gradle applies `com.google.gms.google-services` only when that file exists (`settings.gradle.kts` declares the plugin with `apply false`; `app/build.gradle.kts` applies it conditionally). Fresh clones and CI without the JSON still configure/build; FCM remains a no-op until the file is present.

### 5.2 iOS (`GoogleService-Info.plist` & Apple APNs)

1. In Firebase Console, add an iOS app matching your iOS bundle identifier (`com.myworkspace.myWorkspace`).
2. Download `GoogleService-Info.plist` and place it at:
   ```text
   mobile/ios/Runner/GoogleService-Info.plist
   ```
   The Xcode Runner target already references this file in **Copy Bundle Resources** so it is packaged when present.
3. Configure Apple Push Notification service (APNs) for iOS delivery:
   - In [Apple Developer Portal](https://developer.apple.com/account/resources/authkeys/list), create an **APNs Auth Key (`.p8`)** and note your **Key ID** and **Team ID**.
   - In Firebase Console → **Project Settings → Cloud Messaging → Apple app configuration**, upload the `.p8` key and enter the Key ID and Team ID.
   - In Xcode (`mobile/ios/Runner.xcworkspace`), enable **Push Notifications** and **Background Modes → Remote notifications** under **Signing & Capabilities**.
4. For GitHub Actions IPA builds, optionally set repository secret `GOOGLE_SERVICE_INFO_PLIST_BASE64` (base64 of the plist). When unset, the workflow prints a notice, writes a stub plist so the Xcode resource reference still resolves, and push stays a no-op.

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

**Triggers (CI-safe):** `workflow_dispatch` (manual) and pushes of tags matching `ios-v*` only. It does **not** run on ordinary pushes/PRs to `supabase` or `main`. If Apple secrets are missing when it does run, signing/build steps are skipped with a notice instead of failing the job. When Apple secrets **are** present, empty `SUPABASE_URL` / `SUPABASE_ANON_KEY` fail the job early (before the long IPA build) with a clear error.

### Repository secrets

| Secret | Required for signed build | Purpose |
|--------|---------------------------|---------|
| `APPLE_TEAM_ID` | Yes | ExportOptions / signing team |
| `IOS_DISTRIBUTION_CERTIFICATE_P12_BASE64` | Yes | Distribution `.p12` |
| `IOS_DISTRIBUTION_CERTIFICATE_PASSWORD` | Yes | `.p12` password |
| `IOS_PROVISIONING_PROFILE_BASE64` | Yes | App Store `.mobileprovision` |
| `SUPABASE_URL` | Yes (when Apple secrets present) | `--dart-define` for release |
| `SUPABASE_ANON_KEY` | Yes (when Apple secrets present) | `--dart-define` for release |
| `GOOGLE_SERVICE_INFO_PLIST_BASE64` | No | Firebase `GoogleService-Info.plist`; omit → notice + stub, push no-op |
| `APP_STORE_CONNECT_API_KEY_ID` | No (TestFlight only) | ASC API key id |
| `APP_STORE_CONNECT_API_ISSUER_ID` | No (TestFlight only) | ASC issuer |
| `APP_STORE_CONNECT_API_KEY_P8` | No (TestFlight only) | Base64 `.p8` private key |

### Base64 encode on Windows (PowerShell)

Copy each file to the clipboard as base64, then paste into the GitHub secret value:

```powershell
# Distribution certificate (.p12)
[Convert]::ToBase64String([IO.File]::ReadAllBytes("AuthKeyOrDist.p12")) | Set-Clipboard

# Provisioning profile
[Convert]::ToBase64String([IO.File]::ReadAllBytes("MyWorkspace_AppStore.mobileprovision")) | Set-Clipboard

# App Store Connect API private key (.p8) — optional TestFlight upload
[Convert]::ToBase64String([IO.File]::ReadAllBytes("AuthKey_XXXXXXXXXX.p8")) | Set-Clipboard

# Firebase iOS config (optional FCM on CI)
[Convert]::ToBase64String([IO.File]::ReadAllBytes("GoogleService-Info.plist")) | Set-Clipboard
```

macOS / Linux equivalent: `base64 -i GoogleService-Info.plist | pbcopy` (macOS) or `base64 -w0 google-services.json` (Linux).

Manual owner steps:

1. Apple Developer Program membership + App Store Connect app record.
2. Create iOS Distribution certificate + App Store provisioning profile for `com.myworkspace.myWorkspace`.
3. Base64-encode the `.p12` and `.mobileprovision` into GitHub Actions secrets (PowerShell examples above).
4. Create an App Store Connect API key (`.p8`) for optional TestFlight upload.
5. Set `SUPABASE_URL` / `SUPABASE_ANON_KEY` secrets for release dart-defines (required once Apple signing secrets are configured).
6. Optionally set `GOOGLE_SERVICE_INFO_PLIST_BASE64` for FCM on the IPA.
7. Run **Actions → iOS Build** → `workflow_dispatch` (optionally tick Upload to TestFlight).
