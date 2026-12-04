# My Workspace — Mobile (Bayt)

Flutter app for the shared household budget and shopping tracker. Feature-first
clean architecture with Riverpod, go_router, easy_localization
(`ar-EG` RTL / `en-US` LTR) and Stitch light/dark themes.

On the `supabase` branch the app prefers Supabase (Auth, RLS queries, RPCs,
Realtime, Edge Functions) when dart-defines are set; otherwise it falls back to
the Go API via Dio + WebSocket.

Architecture: [`../docs/ARCHITECTURE.md`](../docs/ARCHITECTURE.md),
Supabase setup: [`../docs/SUPABASE_SETUP.md`](../docs/SUPABASE_SETUP.md).

## Requirements

- Flutter 3.50+ (Dart 3.14). The app uses `package:material_ui` (Flutter 3.50
  split Material out of the framework).
- A Supabase project **or** the Go API running locally.

## Run (Supabase)

```bash
cd mobile
flutter pub get
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY
```

## Run (Go API fallback)

```bash
cd mobile
flutter pub get
flutter run
```

Endpoints default to `http://localhost:8080/v1` and
`ws://localhost:8080/v1/ws`. On the Android emulator:

```bash
flutter run \
  --dart-define=API_BASE_URL=http://10.0.2.2:8080/v1 \
  --dart-define=WS_URL=ws://10.0.2.2:8080/v1/ws
```

## Checks

```bash
flutter analyze
flutter test
```

## Reports export

PDF (`pdf` + IBM Plex Sans Arabic) and Excel (`excel`, Summary sheet columns
matching the legacy Go exporter) are generated on-device and shared via a temp
file (`path_provider` + `share_plus`). See `pubspec.yaml` dependency overrides
needed to resolve `excel` alongside `pdf`.

## Layout

```text
lib/
  main.dart, app.dart
  core/
    theme/      Stitch tokens (light + dark), spacing, radii, theme mode
    l10n/       locales, RTL helpers, locale-change rebuild
    network/    Dio client, Bearer + refresh-on-401 interceptor, AppException
    supabase/   supabaseClientProvider (null when unconfigured)
    realtime/   Supabase Realtime → WsEvent bridge
    ws/         WebSocket client + event envelope parser (/v1/ws)
    router/     go_router, redirects, 4-tab shell (StatefulShellRoute)
    storage/    secure token store + shared_preferences
    widgets/    AppCard (12–16 px radius), PrimaryButton, text field
  features/
    onboarding/ auth/{data,domain,presentation}/ home/ pending_orders/
    shopping/ reports/ settings/
assets/translations/  ar-EG.json, en-US.json
assets/fonts/         IBM Plex Sans Arabic (OFL) for PDF export
test/                 unit + widget tests
```

## Flow

Splash → (no session) onboarding on first launch, otherwise login → after
sign-in, name setup when `display_name` is empty → 4-tab shell
(Workspaces, Pending, Reports, Settings).

## Conventions

- Colors, spacing and radii come from the theme. Feature widgets do not
  hardcode colors.
- Cards use a 12–16 px radius. There are no avatars and no product images.
- Tokens / Supabase session are stored securely. Do not commit secrets,
  `GoogleService-Info.plist`, or `google-services.json` with production keys.
