import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Non-sensitive device preferences (theme, onboarding flag).
///
/// The locale is persisted by `easy_localization` itself.
class PrefsStore {
  PrefsStore(this._prefs);

  static const _themeKey = 'theme_mode';
  static const _onboardingKey = 'onboarding_seen';

  final SharedPreferences _prefs;

  ThemeMode get themeMode => themeModeFromName(_prefs.getString(_themeKey));

  Future<void> setThemeMode(ThemeMode mode) =>
      _prefs.setString(_themeKey, mode.name);

  bool get onboardingSeen => _prefs.getBool(_onboardingKey) ?? false;

  Future<void> setOnboardingSeen() => _prefs.setBool(_onboardingKey, true);

  static ThemeMode themeModeFromName(String? name) {
    return ThemeMode.values.firstWhere(
      (m) => m.name == name,
      orElse: () => ThemeMode.system,
    );
  }
}
