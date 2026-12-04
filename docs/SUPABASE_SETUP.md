# Supabase & Firebase FCM Setup Guide

This guide covers configuring the Supabase backend (database migrations, `pg_cron`, Edge Functions) and Firebase Cloud Messaging (FCM) for the Flutter mobile app.

---

## 1. Apply Database Migrations

Migrations live in `supabase/migrations/`:

1. `supabase/migrations/0001_schema_and_rls.sql` — Tables, auth profile trigger, and strict Row-Level Security (RLS) policies.
2. `supabase/migrations/0002_rpc_and_cron.sql` — RPC functions (`purchase_order`, `join_workspace_by_invite_code`, monthly budget renewal) and scheduled jobs.

### Option A: Supabase CLI (Recommended)

```bash
supabase link --project-ref <YOUR_PROJECT_REF>
supabase db push
```

### Option B: Supabase Dashboard SQL Editor

1. Open your project in the [Supabase Dashboard](https://supabase.com/dashboard).
2. Navigate to **SQL Editor**.
3. Run `supabase/migrations/0001_schema_and_rls.sql` in full.
4. Run `supabase/migrations/0002_rpc_and_cron.sql` in full.

---

## 2. Enable `pg_cron` Extension

Monthly recurring budget renewal relies on `pg_cron`:

1. In the Supabase Dashboard, go to **Database → Extensions**.
2. Search for `pg_cron` and enable it.
3. Re-run the cron schedule statement from `0002_rpc_and_cron.sql` if the migration was applied before `pg_cron` was enabled.

---

## 3. Configure Secrets & Deploy Edge Functions

The Edge Functions live in `supabase/functions/`:

- `notify-shopping` — Sends FCM HTTP v1 push notifications to other workspace members when a member starts a shopping trip.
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

## 4. Configure Firebase in the Flutter Mobile App

> **Important:** Do **not** commit `GoogleService-Info.plist` or `google-services.json` to version control if they contain production project credentials. The app's `PushNotificationService` degrades gracefully to a no-op when these files are absent (e.g., in CI or unit tests).

### 4.1 Android (`google-services.json`)

1. In Firebase Console, add an Android app matching your Android application ID.
2. Download `google-services.json` and place it at:
   ```text
   mobile/android/app/google-services.json
   ```

### 4.2 iOS (`GoogleService-Info.plist` & Apple APNs)

1. In Firebase Console, add an iOS app matching your iOS bundle identifier.
2. Download `GoogleService-Info.plist` and place it at:
   ```text
   mobile/ios/Runner/GoogleService-Info.plist
   ```
3. Configure Apple Push Notification service (APNs) for iOS delivery:
   - In [Apple Developer Portal](https://developer.apple.com/account/resources/authkeys/list), create an **APNs Auth Key (`.p8`)** and note your **Key ID** and **Team ID**.
   - In Firebase Console → **Project Settings → Cloud Messaging → Apple app configuration**, upload the `.p8` key and enter the Key ID and Team ID.
   - In Xcode (`mobile/ios/Runner.xcworkspace`), enable **Push Notifications** and **Background Modes → Remote notifications** under **Signing & Capabilities**.
