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
  static const _pendingInviteAtKey = 'pending_invite_at_ms';

  /// Deep-link pending invites older than this are ignored and cleared.
  static const pendingInviteTtl = Duration(hours: 24);

  final SharedPreferences _prefs;

  ThemeMode get themeMode => themeModeFromName(_prefs.getString(_themeKey));

  Future<void> setThemeMode(ThemeMode mode) =>
      _prefs.setString(_themeKey, mode.name);

  bool get onboardingSeen => _prefs.getBool(_onboardingKey) ?? false;

  Future<void> setOnboardingSeen() => _prefs.setBool(_onboardingKey, true);

  String? get pendingInviteToken {
    if (isPendingInviteExpired) return null;
    return _prefs.getString(_pendingInviteTokenKey);
  }

  String? get pendingInviteCode {
    if (isPendingInviteExpired) return null;
    return _prefs.getString(_pendingInviteCodeKey);
  }

  /// UTC millis when the pending invite was stored, or null if none/expired.
  int? get pendingInviteStoredAtMs {
    if (isPendingInviteExpired) return null;
    return _prefs.getInt(_pendingInviteAtKey);
  }

  /// True when a stored pending invite is missing a timestamp or older than TTL.
  bool get isPendingInviteExpired {
    final hasPayload = (_prefs.getString(_pendingInviteTokenKey)?.isNotEmpty ??
            false) ||
        (_prefs.getString(_pendingInviteCodeKey)?.isNotEmpty ?? false);
    if (!hasPayload) return false;
    final at = _prefs.getInt(_pendingInviteAtKey);
    if (at == null) return true;
    final stored = DateTime.fromMillisecondsSinceEpoch(at, isUtc: true);
    final age = DateTime.now().toUtc().difference(stored);
    return age > pendingInviteTtl || age.isNegative;
  }

  Future<void> setPendingInvite({String? token, String? code}) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    if (token != null && token.isNotEmpty) {
      await _prefs.setString(_pendingInviteTokenKey, token);
      await _prefs.remove(_pendingInviteCodeKey);
      await _prefs.setInt(_pendingInviteAtKey, now);
      return;
    }
    if (code != null && code.isNotEmpty) {
      await _prefs.setString(_pendingInviteCodeKey, code);
      await _prefs.remove(_pendingInviteTokenKey);
      await _prefs.setInt(_pendingInviteAtKey, now);
      return;
    }
    await clearPendingInvite();
  }

  Future<void> clearPendingInvite() async {
    await _prefs.remove(_pendingInviteTokenKey);
    await _prefs.remove(_pendingInviteCodeKey);
    await _prefs.remove(_pendingInviteAtKey);
  }

  /// Drops expired pending invites. Safe to call on every read.
  Future<void> clearExpiredPendingInvite() async {
    if (isPendingInviteExpired) {
      await clearPendingInvite();
    }
  }

  static ThemeMode themeModeFromName(String? name) {
    return ThemeMode.values.firstWhere(
      (m) => m.name == name,
      orElse: () => ThemeMode.system,
    );
  }
}
