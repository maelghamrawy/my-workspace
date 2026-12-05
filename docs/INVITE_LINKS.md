# Invite deep links & app links

Bayt shares workspace invites as **links** (plus the short typed invite code as a fallback). This document is what the **app owner** must host and configure so HTTPS links open the installed app.

## Link shapes

| Kind | Example | Works without a domain? |
|------|---------|-------------------------|
| Custom scheme | `bayt://join/<invite_token>` | Yes |
| HTTPS app / universal link | `https://<APP_LINK_HOST>/join/<invite_token>` | No — needs hosting + store config |
| Code fallback | `bayt://join?code=HOME7K2A` | Yes |

`<invite_token>` is a 64-character hex string from Postgres (`workspaces.invite_token`). It is **not** the short typed `invite_code`.

Build-time host override:

```bash
flutter run \
  --dart-define=SUPABASE_URL=... \
  --dart-define=SUPABASE_ANON_KEY=... \
  --dart-define=APP_LINK_HOST=invite.yourdomain.com
```

Default placeholder host: `invite.example.com` (matches Android intent-filter + iOS entitlements template). With the placeholder, the app **shares and accepts only custom-scheme links** (`bayt://`) — HTTPS invites are rejected until a real `APP_LINK_HOST` is set. When configured, the parser accepts **only** `https://<exact APP_LINK_HOST>/join/…` (no `http`, no other hosts, no userinfo, no subdomain tricks). Tokens in links must be exactly 64 hex characters.

## Current invite security (server)

- Typed join: `join_workspace_by_code(p_invite_code)` — 8-char code, case-insensitive.
- Link join: `join_workspace_by_token(p_invite_token)` — exact 64-hex token, SECURITY DEFINER, `authenticated` only.
- Invalid / unknown tokens raise the same `INVALID_INVITE_TOKEN` (no enumeration).
- Token joins only the workspace that owns that token.
- **Rotate / invalidate links:** members call `rotate_invite_token(workspace_id)` (same gate as workspace settings update). The typed `invite_code` is unchanged; prior deep links stop working. Available in the invite share UI as **Reset invite link**.
- Pending deep-link credentials on device expire after **24 hours** and are cleared on successful join, definitive join failure, and sign-out.

Go API fallback: no token endpoint. The Flutter client degrades to the typed-code join UI (`invite_link_unsupported`).

## Android — App Links

Already in `mobile/android/app/src/main/AndroidManifest.xml`:

1. Custom scheme intent-filter for `bayt://join/…`
2. HTTPS intent-filter with `android:autoVerify="true"` for `https://invite.example.com/join…`

**Owner steps:**

1. Choose a real host and set `APP_LINK_HOST`.
2. Replace `android:host="invite.example.com"` in the manifest with that host (keep `pathPrefix="/join"`).
3. Host Digital Asset Links at:

   `https://<APP_LINK_HOST>/.well-known/assetlinks.json`

   Example (replace package name / SHA-256 fingerprints with your release signing cert):

   ```json
   [{
     "relation": ["delegate_permission/common.handle_all_urls"],
     "target": {
       "namespace": "android_app",
       "package_name": "com.myworkspace.my_workspace",
       "sha256_cert_fingerprints": ["AA:BB:CC:…"]
     }
   }]
   ```

4. Do **not** commit production keystores or fingerprints into this repo.

## iOS — URL scheme & Universal Links

**Custom scheme (already wired):** `CFBundleURLTypes` → `bayt` in `ios/Runner/Info.plist`.

**Universal Links template:** `ios/Runner/Runner.entitlements` contains

```xml
<key>com.apple.developer.associated-domains</key>
<array>
  <string>applinks:invite.example.com</string>
</array>
```

This file is **not** referenced by `CODE_SIGN_ENTITLEMENTS` in the Xcode project on purpose, so the existing `ios-build` workflow keeps working without an Associated Domains capability on the App ID.

**Owner steps when ready for HTTPS universal links:**

1. In Apple Developer → Identifiers → App ID, enable **Associated Domains**.
2. Replace `invite.example.com` in `Runner.entitlements` with your `APP_LINK_HOST`.
3. In Xcode (Runner target → Build Settings), set  
   `CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements`  
   for Debug / Release / Profile — **or** open the entitlements file in Xcode’s Signing & Capabilities UI.
4. Host the Apple App Site Association file at:

   `https://<APP_LINK_HOST>/.well-known/apple-app-site-association`  
   (no file extension; `application/json`)

   Example:

   ```json
   {
     "applinks": {
       "apps": [],
       "details": [{
         "appID": "<APPLE_TEAM_ID>.com.myworkspace.myWorkspace",
         "paths": ["/join", "/join/*"]
       }]
     }
   }
   ```

   `<APPLE_TEAM_ID>` is team-specific — use the same value as the `APPLE_TEAM_ID` secret in `.github/workflows/ios-build.yml`. Do not hard-code a real team ID in the repo.

5. Optional soft landing page at `/join/<token>` that shows “Open in Bayt” with a `bayt://join/<token>` button for users without the app.

## Flutter packages

- `app_links` — initial + stream deep links → `/join`
- `share_plus` — system share sheet
- `url_launcher` — `https://wa.me/?text=…` with share-sheet fallback

## Glossary

| Term | Meaning |
|------|---------|
| Invite code | Short human-typed join code (`invite_code`, 8 chars) |
| Invite token | Unguessable deep-link secret (`invite_token`, 64 hex chars) |
| APP_LINK_HOST | Dart-define / manifest host for HTTPS links |
| Custom scheme | `bayt://` URL that opens the app without DNS |
