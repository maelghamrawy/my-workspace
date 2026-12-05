import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_workspace/app.dart';
import 'package:my_workspace/core/l10n/app_locales.dart';
import 'package:my_workspace/core/storage/auth_tokens.dart';
import 'package:my_workspace/core/storage/prefs_store.dart';
import 'package:my_workspace/core/storage/storage_providers.dart';
import 'package:my_workspace/core/storage/token_store.dart';
import 'package:my_workspace/core/theme/app_theme.dart';
import 'package:my_workspace/core/theme/theme_mode_provider.dart';
import 'package:my_workspace/features/auth/domain/app_user.dart';
import 'package:my_workspace/features/auth/domain/auth_repository.dart';
import 'package:my_workspace/features/auth/domain/auth_session.dart';
import 'package:my_workspace/features/auth/presentation/providers/auth_controller.dart';
import 'package:my_workspace/features/reports/domain/reports_repository.dart';
import 'package:my_workspace/features/reports/presentation/reports_controller.dart';
import 'package:my_workspace/features/shopping/domain/shopping_repository.dart';
import 'package:my_workspace/features/shopping/presentation/shopping_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_reports_repository.dart';
import 'fake_shopping_repository.dart';

const testUser = AppUser(
  id: '11111111-1111-1111-1111-111111111111',
  email: 'sam@example.com',
  displayName: 'Sam',
  locale: 'en-US',
  theme: 'system',
);

const testUserNoName = AppUser(
  id: '11111111-1111-1111-1111-111111111111',
  email: 'sam@example.com',
  displayName: '',
  locale: 'en-US',
  theme: 'system',
);

const testTokens = AuthTokens(accessToken: 'access', refreshToken: 'refresh');

/// Hand-written fake: no network, configurable session.
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({this.signedIn = false, this.user = testUser});

  bool signedIn;
  AppUser user;
  String? lastFcmToken;
  bool deleted = false;
  Object? deleteError;

  @override
  Future<bool> hasTokens() async => signedIn;

  @override
  Future<AppUser> getMe() async => user;

  @override
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    signedIn = true;
    return AuthSession(user: user, tokens: testTokens);
  }

  @override
  Future<AuthSession> register({
    required String email,
    required String password,
    String? displayName,
    String? locale,
    String? theme,
  }) async {
    signedIn = true;
    return AuthSession(user: user, tokens: testTokens);
  }

  @override
  Future<AuthTokens> refresh() async => testTokens;

  @override
  Future<AppUser> patchMe({
    String? displayName,
    String? locale,
    String? theme,
    String? fcmToken,
  }) async {
    if (fcmToken != null) lastFcmToken = fcmToken;
    user = AppUser(
      id: user.id,
      email: user.email,
      displayName: displayName ?? user.displayName,
      locale: locale ?? user.locale,
      theme: theme ?? user.theme,
    );
    return user;
  }

  @override
  Future<void> signOut() async => signedIn = false;

  @override
  Future<void> deleteAccount() async {
    if (deleteError != null) throw deleteError!;
    deleted = true;
    signedIn = false;
  }
}

/// Loads translations from the asset bundle and prepares fake storage.
Future<void> initTestEnvironment() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  await EasyLocalization.ensureInitialized();
  EasyLocalization.logger.enableBuildModes = [];
}

/// Pumps until translations (real asset IO) and animations have finished.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await tester.pumpAndSettle();
}

Future<List<Override>> _overrides(
  FakeAuthRepository repo, {
  bool onboardingSeen = false,
  ShoppingRepository? shopping,
  ReportsRepository? reports,
  ReportShareGateway? share,
  List<Override> extra = const [],
}) async {
  SharedPreferences.setMockInitialValues({
    if (onboardingSeen) 'onboarding_seen': true,
  });
  final prefs = await SharedPreferences.getInstance();
  return [
    prefsStoreProvider.overrideWithValue(PrefsStore(prefs)),
    tokenStoreProvider.overrideWithValue(InMemoryTokenStore()),
    authRepositoryProvider.overrideWithValue(repo),
    shoppingRepositoryProvider.overrideWithValue(
      shopping ?? FakeShoppingRepository(),
    ),
    reportsRepositoryProvider.overrideWithValue(
      reports ?? FakeReportsRepository(),
    ),
    reportShareGatewayProvider.overrideWithValue(
      share ?? RecordingShareGateway(),
    ),
    useGoogleFontsProvider.overrideWithValue(false),
    ...extra,
  ];
}

/// Reads the real catalogs from disk synchronously. The default asset loader
/// caches a future across tests, which never completes in later fake-async
/// test zones.
class _DiskAssetLoader extends AssetLoader {
  const _DiskAssetLoader();

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) {
    final file = File('$path/${locale.languageCode}-${locale.countryCode}.json');
    return Future.value(
      jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
    );
  }
}

Widget _localized(Locale locale, Widget child) => EasyLocalization(
      supportedLocales: AppLocales.supported,
      path: AppLocales.translationsPath,
      assetLoader: const _DiskAssetLoader(),
      fallbackLocale: AppLocales.fallback,
      startLocale: locale,
      saveLocale: false,
      useOnlyLangCode: false,
      child: child,
    );

/// Pumps the full [App] (router, auth bootstrap, shell).
Future<void> pumpApp(
  WidgetTester tester, {
  required FakeAuthRepository repo,
  Locale locale = AppLocales.english,
  bool onboardingSeen = false,
  ShoppingRepository? shopping,
  ReportsRepository? reports,
  ReportShareGateway? share,
  List<Override> extra = const [],
}) async {
  final overrides = await _overrides(
    repo,
    onboardingSeen: onboardingSeen,
    shopping: shopping,
    reports: reports,
    share: share,
    extra: extra,
  );
  await tester.pumpWidget(
    _localized(
      locale,
      ProviderScope(
        overrides: overrides,
        child: const App(),
      ),
    ),
  );
  await settle(tester);
}

/// Pumps a single screen inside a minimal router so `context.go` works.
Future<void> pumpScreen(
  WidgetTester tester,
  Widget screen, {
  Locale locale = AppLocales.english,
  ThemeMode themeMode = ThemeMode.light,
  FakeAuthRepository? repo,
  ShoppingRepository? shopping,
  ReportsRepository? reports,
  ReportShareGateway? share,
  List<Override> extra = const [],
}) async {
  final overrides = await _overrides(
    repo ?? FakeAuthRepository(),
    shopping: shopping,
    reports: reports,
    share: share,
    extra: extra,
  );
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => screen),
      GoRoute(path: '/login', builder: (_, _) => const SizedBox()),
      GoRoute(path: '/register', builder: (_, _) => const SizedBox()),
    ],
  );
  await tester.pumpWidget(
    _localized(
      locale,
      ProviderScope(
        overrides: overrides,
        child: Builder(
          builder: (context) => MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: appLocalizationsDelegates(context),
            supportedLocales: context.supportedLocales,
            locale: context.locale,
            themeMode: themeMode,
            theme: AppTheme.light(
              locale: locale,
              useGoogleFonts: false,
            ),
            darkTheme: AppTheme.dark(
              locale: locale,
              useGoogleFonts: false,
            ),
            builder: (context, child) => Directionality(
              textDirection: AppLocales.directionOf(locale),
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    ),
  );
  await settle(tester);
  // Mirror App's post-frame bootstrap so screens see resolved auth.
  final container = ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  );
  await container.read(authControllerProvider.notifier).bootstrap();
  await settle(tester);
}
