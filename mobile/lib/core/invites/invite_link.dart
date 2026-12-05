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
  /// Accepted:
  /// - `bayt://join/<64-hex-token>` / `bayt://join?token=` / `?code=`
  /// - `https://<APP_LINK_HOST>/join/<token>` only when a real host is configured
  ///
  /// Rejected: `http`, foreign hosts, subdomain tricks, userinfo, malformed
  /// tokens, and all HTTPS when [APP_LINK_HOST] is unset/placeholder.
  ///
  /// [appLinkHost] / [httpsEnabled] override config for unit tests.
  static InviteCredential? parse(
    Uri uri, {
    String? appLinkHost,
    bool? httpsEnabled,
  }) {
    final scheme = uri.scheme.toLowerCase();
    final isCustom = scheme == InviteLinkConfig.scheme;
    final isHttps = scheme == 'https';
    if (!isCustom && !isHttps) return null;

    // userinfo is never allowed (https://evil@host/… phishing).
    if (uri.userInfo.isNotEmpty) return null;

    final configuredHost =
        (appLinkHost ?? InviteLinkConfig.appLinkHost).toLowerCase();
    final allowHttps = httpsEnabled ?? !InviteLinkConfig.isPlaceholderHost;

    if (isHttps) {
      if (!allowHttps) return null;
      if (configuredHost.isEmpty) return null;
      // Exact host match only — no subdomain suffix tricks.
      if (uri.host.toLowerCase() != configuredHost) return null;
      if (!_pathLooksLikeJoin(uri)) return null;
    } else if (isCustom) {
      if (uri.host.toLowerCase() != InviteLinkConfig.joinPath) return null;
    }

    final tokenParam = uri.queryParameters['token']?.trim();
    final codeParam = uri.queryParameters['code']?.trim();

    // Explicit token= must be exactly 64 hex or the whole URI is rejected.
    if (tokenParam != null && tokenParam.isNotEmpty) {
      if (!_looksLikeToken(tokenParam)) return null;
      return InviteCredential.token(tokenParam.toLowerCase());
    }

    // Path token: bayt://join/<token> or https://host/join/<token>
    final pathToken = _pathTokenCandidate(uri, isCustom: isCustom);
    if (pathToken != null) {
      if (_looksLikeToken(pathToken)) {
        return InviteCredential.token(pathToken.toLowerCase());
      }
      // Non-token path segment is only accepted as a typed invite code when
      // it looks like one; otherwise reject (malformed token).
      if (_looksLikeInviteCode(pathToken)) {
        return InviteCredential.code(pathToken);
      }
      return null;
    }

    if (codeParam != null && codeParam.isNotEmpty) {
      if (!_looksLikeInviteCode(codeParam)) return null;
      return InviteCredential.code(codeParam);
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

  static String? _pathTokenCandidate(Uri uri, {required bool isCustom}) {
    if (isCustom) {
      // bayt://join/<candidate>
      if (uri.pathSegments.isEmpty) return null;
      final candidate = uri.pathSegments.first.trim();
      return candidate.isEmpty ? null : candidate;
    }
    // https://host/join/<candidate>
    if (!_pathLooksLikeJoin(uri)) return null;
    if (uri.pathSegments.length < 2) return null;
    final candidate = uri.pathSegments[1].trim();
    return candidate.isEmpty ? null : candidate;
  }

  static bool _looksLikeToken(String value) {
    final v = value.trim().toLowerCase();
    return v.length == 64 && RegExp(r'^[0-9a-f]+$').hasMatch(v);
  }

  /// Typed invite codes: 6–32 chars from the generation alphabet (case-insensitive).
  static bool _looksLikeInviteCode(String value) {
    final v = value.trim();
    if (v.length < 6 || v.length > 32) return false;
    return RegExp(r'^[A-Za-z0-9]+$').hasMatch(v);
  }
}
