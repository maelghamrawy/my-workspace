import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/l10n/app_locales.dart';
import 'core/storage/prefs_store.dart';
import 'core/storage/storage_providers.dart';

// Firebase is intentionally not wired yet. A later ticket adds
// `firebase_options.dart` and `Firebase.initializeApp(...)` here.

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await EasyLocalization.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();

  runApp(
    EasyLocalization(
      supportedLocales: AppLocales.supported,
      path: AppLocales.translationsPath,
      fallbackLocale: AppLocales.fallback,
      startLocale: null,
      child: ProviderScope(
        overrides: [
          prefsStoreProvider.overrideWithValue(PrefsStore(prefs)),
        ],
        child: const App(),
      ),
    ),
  );
}
