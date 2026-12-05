import 'invite_link_config.dart';

/// Credentials carried by an invite deep link or typed join form.
class InviteCredential {
  const InviteCredential.token(this.token) : code = null;

  const InviteCredential.code(this.code) : token = null;

  final String? token;
  final String? code;

  bool get hasToken => token != null && token!.isNotEmpty;

  bool get hasCode => code != null && code!.trim().isNotEmpty;

  bool get isEmpty => !hasToken && !hasCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InviteCredential && other.token == token && other.code == code;

  @override
  int get hashCode => Object.hash(token, code);
}

/// Parse / build invite URLs and localized share copy.
abstract final class InviteLinks {
  /// Builds the preferred shareable link for a workspace.
  ///
  /// Prefers the unguessable [inviteToken] when present. Falls back to a
  /// `code=` link (or bare code messaging) for Go-API workspaces without tokens.
  static Uri buildLink({
    required String inviteCode,
    String? inviteToken,
  }) {
    final token = inviteToken?.trim();
    if (token != null && token.isNotEmpty) {
      return _joinUri(token: token);
    }
    return _joinUri(code: inviteCode.trim());
  }

  /// Custom-scheme link that works offline / without a hosted domain.
  static Uri buildCustomSchemeLink({
    required String inviteCode,
    String? inviteToken,
  }) {
    final token = inviteToken?.trim();
    if (token != null && token.isNotEmpty) {
      return Uri(
        scheme: InviteLinkConfig.scheme,
        host: InviteLinkConfig.joinPath,
        pathSegments: [token],
      );
    }
    return Uri(
      scheme: InviteLinkConfig.scheme,
      host: InviteLinkConfig.joinPath,
      queryParameters: {'code': inviteCode.trim()},
    );
  }

  /// HTTPS app-link form (requires [InviteLinkConfig.appLinkHost] hosting).
  static Uri buildHttpsLink({
    required String inviteCode,
    String? inviteToken,
  }) {
    final token = inviteToken?.trim();
    if (token != null && token.isNotEmpty) {
      return Uri.https(
        InviteLinkConfig.appLinkHost,
        '/${InviteLinkConfig.joinPath}/$token',
      );
    }
    return Uri.https(
      InviteLinkConfig.appLinkHost,
      '/${InviteLinkConfig.joinPath}',
      {'code': inviteCode.trim()},
    );
  }

  /// Parses custom-scheme or HTTPS invite URIs into a credential.
  ///
  /// Supported shapes:
  /// - `bayt://join/<token>`
  /// - `bayt://join?token=<token>` / `bayt://join?code=<code>`
  /// - `https://<host>/join/<token>`
  /// - `https://<host>/join?token=…` / `?code=…`
  static InviteCredential? parse(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    final isCustom = scheme == InviteLinkConfig.scheme;
    final isHttps = scheme == 'https' || scheme == 'http';
    if (!isCustom && !isHttps) return null;

    if (isHttps) {
      final host = uri.host.toLowerCase();
      if (host != InviteLinkConfig.appLinkHost.toLowerCase()) {
        // Still accept well-formed /join paths from any host in tests /
        // alternate domains; production builds pin APP_LINK_HOST.
        if (!_pathLooksLikeJoin(uri)) return null;
      }
    }

    final tokenParam = uri.queryParameters['token']?.trim();
    final codeParam = uri.queryParameters['code']?.trim();

    final segments = uri.pathSegments
        .where((s) => s.isNotEmpty)
        .map((s) => s.toLowerCase() == InviteLinkConfig.joinPath ? '' : s)
        .where((s) => s.isNotEmpty)
        .toList();

    // bayt://join/<token> → host=join, path=/<token>
    if (isCustom &&
        uri.host.toLowerCase() == InviteLinkConfig.joinPath &&
        uri.pathSegments.isNotEmpty) {
      final candidate = uri.pathSegments.first.trim();
      if (_looksLikeToken(candidate)) {
        return InviteCredential.token(candidate.toLowerCase());
      }
      if (candidate.isNotEmpty) {
        return InviteCredential.code(candidate);
      }
    }

    if (_pathLooksLikeJoin(uri) ||
        (isCustom && uri.host.toLowerCase() == InviteLinkConfig.joinPath)) {
      if (tokenParam != null && tokenParam.isNotEmpty) {
        return InviteCredential.token(tokenParam.toLowerCase());
      }
      if (segments.isNotEmpty && _looksLikeToken(segments.first)) {
        return InviteCredential.token(segments.first.toLowerCase());
      }
      if (codeParam != null && codeParam.isNotEmpty) {
        return InviteCredential.code(codeParam);
      }
      if (segments.isNotEmpty) {
        return InviteCredential.code(segments.first);
      }
    }

    return null;
  }

  /// Localized share body for WhatsApp / system share sheet.
  static String shareMessage({
    required String localeLanguageCode,
    required String workspaceName,
    required String inviteCode,
    required String link,
  }) {
    final isAr = localeLanguageCode.toLowerCase().startsWith('ar');
    if (isAr) {
      return 'انضم لمساحة "$workspaceName" في بيت عبر هذا الرابط:\n$link\n'
          'أو استخدم رمز الدعوة: $inviteCode';
    }
    return 'Join my "$workspaceName" workspace on Bayt with this link:\n$link\n'
        'Or use invite code: $inviteCode';
  }

  static Uri _joinUri({String? token, String? code}) {
    // Prefer HTTPS when a real host is configured; otherwise custom scheme
    // so shared links still open the app without a domain.
    if (!InviteLinkConfig.isPlaceholderHost) {
      if (token != null) {
        return buildHttpsLink(inviteCode: '', inviteToken: token);
      }
      return buildHttpsLink(inviteCode: code ?? '', inviteToken: null);
    }
    if (token != null) {
      return buildCustomSchemeLink(inviteCode: '', inviteToken: token);
    }
    return buildCustomSchemeLink(inviteCode: code ?? '', inviteToken: null);
  }

  static bool _pathLooksLikeJoin(Uri uri) {
    if (uri.pathSegments.isEmpty) return false;
    return uri.pathSegments.first.toLowerCase() == InviteLinkConfig.joinPath;
  }

  static bool _looksLikeToken(String value) {
    final v = value.trim().toLowerCase();
    return v.length == 64 && RegExp(r'^[0-9a-f]+$').hasMatch(v);
  }
}
