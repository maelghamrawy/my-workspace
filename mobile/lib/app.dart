import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/l10n/app_locales.dart';
import 'core/l10n/locale_rebuilder.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_mode_provider.dart';
import 'features/auth/presentation/providers/auth_controller.dart';

/// Root widget. Must live under an `EasyLocalization` and a `ProviderScope`.
class App extends ConsumerStatefulWidget {
  const App({super.key});

  @override
  ConsumerState<App> createState() => _AppState();
}

class _AppState extends ConsumerState<App> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(authControllerProvider.notifier).bootstrap();
    });
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final useGoogleFonts = ref.watch(useGoogleFontsProvider);
    final locale = context.locale;

    return MaterialApp.router(
      title: 'Bayt',
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      localizationsDelegates: appLocalizationsDelegates(context),
      supportedLocales: context.supportedLocales,
      locale: locale,
      themeMode: themeMode,
      theme: AppTheme.light(locale: locale, useGoogleFonts: useGoogleFonts),
      darkTheme: AppTheme.dark(locale: locale, useGoogleFonts: useGoogleFonts),
      builder: (context, child) => LocaleRebuilder(
        child: Directionality(
          textDirection: AppLocales.directionOf(locale),
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }
}
