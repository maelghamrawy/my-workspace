import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/l10n/app_locales.dart';
import 'core/notifications/push_notification_service.dart';
import 'core/storage/prefs_store.dart';
import 'core/storage/storage_providers.dart';
import 'core/supabase/supabase_provider.dart';

const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await EasyLocalization.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();

  SupabaseClient? supabaseClient;
  if (_supabaseUrl.isNotEmpty && _supabaseAnonKey.isNotEmpty) {
    try {
      await Supabase.initialize(
        url: _supabaseUrl,
        publishableKey: _supabaseAnonKey,
      );
      supabaseClient = Supabase.instance.client;
    } catch (error) {
      debugPrint(
        'Supabase: initialization failed, continuing without Supabase ($error)',
      );
    }
  }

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
          if (supabaseClient != null)
            supabaseClientProvider.overrideWithValue(supabaseClient),
        ],
        child: const App(),
      ),
    ),
  );
}
