/// Deep-link / app-link configuration for workspace invites.
///
/// Override the HTTPS host at build time:
/// `--dart-define=APP_LINK_HOST=invite.yourdomain.com`
///
/// Custom scheme `bayt://` works with no domain. HTTPS links need the owner
/// to host Digital Asset Links / AASA — see `docs/INVITE_LINKS.md`.
abstract final class InviteLinkConfig {
  /// Custom URL scheme (no domain required).
  static const scheme = 'bayt';

  /// Path segment used in both custom-scheme and HTTPS links.
  static const joinPath = 'join';

  /// Placeholder HTTPS host for app links / universal links.
  /// Replace via dart-define before shipping production builds.
  static const appLinkHost = String.fromEnvironment(
    'APP_LINK_HOST',
    defaultValue: 'invite.example.com',
  );

  /// True when [appLinkHost] is still the documented placeholder.
  static bool get isPlaceholderHost =>
      appLinkHost == 'invite.example.com' || appLinkHost.isEmpty;
}
