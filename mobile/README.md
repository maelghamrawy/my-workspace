# My Workspace — Mobile (Bayt)

Flutter app for the shared household budget and shopping tracker. Feature-first
clean architecture with Riverpod, go_router, Dio, easy_localization
(`ar-EG` RTL / `en-US` LTR) and Stitch light/dark themes.

Architecture and API: [`../docs/ARCHITECTURE.md`](../docs/ARCHITECTURE.md),
[`../docs/API_CONTRACT.md`](../docs/API_CONTRACT.md).

## Requirements

- Flutter 3.50+ (Dart 3.14). The app uses `package:material_ui` (Flutter 3.50
  split Material out of the framework).
- The Go API running locally (see `../backend`).

## Run

```bash
cd mobile
flutter pub get
flutter run
```

Endpoints default to `http://localhost:8080/v1` and
`ws://localhost:8080/v1/ws`. `localhost` is not the host machine on the Android
emulator, so override per build:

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

## Layout

```text
lib/
  main.dart, app.dart
  core/
    theme/      Stitch tokens (light + dark), spacing, radii, theme mode
    l10n/       locales, RTL helpers, locale-change rebuild
    network/    Dio client, Bearer + refresh-on-401 interceptor, AppException
    ws/         WebSocket client + event envelope parser (/v1/ws)
    router/     go_router, redirects, 4-tab shell (StatefulShellRoute)
    storage/    secure token store + shared_preferences
    widgets/    AppCard (12–16 px radius), PrimaryButton, text field
  features/
    onboarding/ auth/{data,domain,presentation}/ home/ pending_orders/
    reports/ settings/
assets/translations/  ar-EG.json, en-US.json
test/                 unit + widget tests
```

## Flow

Splash → (no tokens) onboarding on first launch, otherwise login → after
sign-in, name setup when `display_name` is empty (`PATCH /me`) → 4-tab shell
(Workspaces, Pending, Reports, Settings). Redirects live in
`lib/core/router/app_redirect.dart`.

## Conventions

- Colors, spacing and radii come from the theme. Feature widgets do not
  hardcode colors.
- Cards use a 12–16 px radius. There are no avatars and no product images.
- Tokens are stored with `flutter_secure_storage`. Do not commit secrets.
- Firebase is not wired yet (a later ticket adds `firebase_options.dart`).
