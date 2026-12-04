import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/l10n/app_locales.dart';
import 'core/notifications/push_notification_service.dart';
import 'core/storage/prefs_store.dart';
import 'core/storage/storage_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await EasyLocalization.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();

  // Safely initialize Firebase Core; degrades to a no-op if native config
  // files are not present in this environment.
  final pushNotificationService = PushNotificationService();
  await pushNotificationService.initialize();

  runApp(
    EasyLocalization(
      supportedLocales: AppLocales.supported,
      path: AppLocales.translationsPath,
      fallbackLocale: AppLocales.fallback,
      startLocale: null,
      child: ProviderScope(
        overrides: [
          prefsStoreProvider.overrideWithValue(PrefsStore(prefs)),
          pushNotificationServiceProvider.overrideWithValue(
            pushNotificationService,
          ),
        ],
        child: const App(),
      ),
    ),
  );
}
