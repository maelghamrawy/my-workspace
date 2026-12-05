import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Non-sensitive device preferences (theme, onboarding flag).
///
/// The locale is persisted by `easy_localization` itself.
class PrefsStore {
  PrefsStore(this._prefs);

  static const _themeKey = 'theme_mode';
  static const _onboardingKey = 'onboarding_seen';
  static const _pendingInviteTokenKey = 'pending_invite_token';
  static const _pendingInviteCodeKey = 'pending_invite_code';

  final SharedPreferences _prefs;

  ThemeMode get themeMode => themeModeFromName(_prefs.getString(_themeKey));

  Future<void> setThemeMode(ThemeMode mode) =>
      _prefs.setString(_themeKey, mode.name);

  bool get onboardingSeen => _prefs.getBool(_onboardingKey) ?? false;

  Future<void> setOnboardingSeen() => _prefs.setBool(_onboardingKey, true);

  String? get pendingInviteToken => _prefs.getString(_pendingInviteTokenKey);

  String? get pendingInviteCode => _prefs.getString(_pendingInviteCodeKey);

  Future<void> setPendingInvite({String? token, String? code}) async {
    if (token != null && token.isNotEmpty) {
      await _prefs.setString(_pendingInviteTokenKey, token);
      await _prefs.remove(_pendingInviteCodeKey);
      return;
    }
    if (code != null && code.isNotEmpty) {
      await _prefs.setString(_pendingInviteCodeKey, code);
      await _prefs.remove(_pendingInviteTokenKey);
      return;
    }
    await clearPendingInvite();
  }

  Future<void> clearPendingInvite() async {
    await _prefs.remove(_pendingInviteTokenKey);
    await _prefs.remove(_pendingInviteCodeKey);
  }

  static ThemeMode themeModeFromName(String? name) {
    return ThemeMode.values.firstWhere(
      (m) => m.name == name,
      orElse: () => ThemeMode.system,
    );
  }
}
