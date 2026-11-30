import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:material_ui/material_ui.dart';

/// Delegates for `MaterialApp`: `material_ui` Material/Cupertino/Widgets
/// localizations (Flutter 3.50 split) plus the easy_localization delegates.
List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates(
  BuildContext context,
) =>
    [
      ...GlobalMaterialLocalizations.delegates,
      ...context.localizationDelegates,
    ];

/// Supported locales and helpers shared by the app shell and Settings.
abstract final class AppLocales {
  static const Locale arabic = Locale('ar', 'EG');
  static const Locale english = Locale('en', 'US');

  static const List<Locale> supported = [arabic, english];
  static const String translationsPath = 'assets/translations';

  /// Arabic is the product default.
  static const Locale fallback = arabic;

  static bool isRtl(Locale locale) => locale.languageCode == 'ar';

  static TextDirection directionOf(Locale locale) =>
      isRtl(locale) ? TextDirection.rtl : TextDirection.ltr;

  /// API form, e.g. `ar-EG`.
  static String toApiTag(Locale locale) =>
      '${locale.languageCode}-${locale.countryCode ?? ''}';

  static Locale? fromApiTag(String? tag) {
    if (tag == null) return null;
    for (final locale in supported) {
      if (toApiTag(locale) == tag) return locale;
    }
    return null;
  }
}
