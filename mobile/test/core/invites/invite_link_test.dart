import 'package:flutter_test/flutter_test.dart';
import 'package:my_workspace/core/invites/invite_link.dart';
import 'package:my_workspace/core/invites/invite_link_config.dart';
import 'package:my_workspace/core/router/app_redirect.dart';
import 'package:my_workspace/core/router/app_routes.dart';

void main() {
  const token =
      '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
  const host = 'invite.bayt.app';

  InviteCredential? parseHttps(String url) => InviteLinks.parse(
        Uri.parse(url),
        appLinkHost: host,
        httpsEnabled: true,
      );

  group('InviteLinks.parse — accepted', () {
    test('parses custom scheme path token', () {
      final uri = Uri.parse('bayt://join/$token');
      expect(InviteLinks.parse(uri), InviteCredential.token(token));
    });

    test('parses custom scheme token query', () {
      expect(
        InviteLinks.parse(Uri.parse('bayt://join?token=$token')),
        InviteCredential.token(token),
      );
    });

    test('parses custom scheme code query', () {
      expect(
        InviteLinks.parse(Uri.parse('bayt://join?code=HOME7K2A')),
        const InviteCredential.code('HOME7K2A'),
      );
    });

    test('parses https join path token when host is configured', () {
      expect(
        parseHttps('https://$host/join/$token'),
        InviteCredential.token(token),
      );
    });

    test('parses https join code query when host is configured', () {
      expect(
        parseHttps('https://$host/join?code=HOME7K2A'),
        const InviteCredential.code('HOME7K2A'),
      );
    });
  });

  group('InviteLinks.parse — rejections', () {
    test('rejects http even with matching host', () {
      expect(parseHttps('http://$host/join/$token'), isNull);
    });

    test('rejects foreign https hosts', () {
      expect(parseHttps('https://evil.example/join/$token'), isNull);
      expect(parseHttps('https://evil.example/join?code=HOME7K2A'), isNull);
    });

    test('rejects subdomain tricks', () {
      expect(parseHttps('https://evil.$host/join/$token'), isNull);
      expect(parseHttps('https://$host.evil.tld/join/$token'), isNull);
    });

    test('rejects userinfo phishing', () {
      expect(
        parseHttps('https://attacker:pw@$host/join/$token'),
        isNull,
      );
      expect(
        InviteLinks.parse(Uri.parse('bayt://user@join/$token')),
        isNull,
      );
    });

    test('rejects HTTPS entirely when host is unset/placeholder', () {
      expect(
        InviteLinks.parse(
          Uri.parse('https://${InviteLinkConfig.appLinkHost}/join/$token'),
        ),
        isNull,
      );
      expect(
        InviteLinks.parse(
          Uri.parse('https://$host/join/$token'),
          appLinkHost: '',
          httpsEnabled: false,
        ),
        isNull,
      );
    });

    test('rejects malformed tokens (not exactly 64 hex)', () {
      expect(
        InviteLinks.parse(Uri.parse('bayt://join?token=abcd')),
        isNull,
      );
      expect(
        InviteLinks.parse(Uri.parse('bayt://join/${token.substring(0, 63)}')),
        isNull,
      );
      expect(
        InviteLinks.parse(Uri.parse('bayt://join/${token}ZZ')),
        isNull,
      );
      expect(
        parseHttps('https://$host/join?token=not-hex-but-sixty-four-chars-pad-pad-pad-pad-pad-xx'),
        isNull,
      );
      expect(
        parseHttps('https://$host/join/${'g' * 64}'),
        isNull,
      );
    });

    test('rejects unrelated schemes', () {
      expect(InviteLinks.parse(Uri.parse('mailto:a@b.c')), isNull);
      expect(InviteLinks.parse(Uri.parse('ftp://$host/join/$token')), isNull);
    });
  });

  group('InviteLinks.shareMessage', () {
    test('english message includes link and code', () {
      final message = InviteLinks.shareMessage(
        localeLanguageCode: 'en',
        workspaceName: 'Groceries',
        inviteCode: 'HOME7K2A',
        link: 'bayt://join/$token',
      );
      expect(message, contains('Groceries'));
      expect(message, contains('HOME7K2A'));
      expect(message, contains('bayt://join/$token'));
      expect(message.toLowerCase(), contains('join'));
    });

    test('arabic message includes link and code', () {
      final message = InviteLinks.shareMessage(
        localeLanguageCode: 'ar',
        workspaceName: 'البيت',
        inviteCode: 'HOME7K2A',
        link: 'bayt://join/$token',
      );
      expect(message, contains('البيت'));
      expect(message, contains('HOME7K2A'));
      expect(message, contains('bayt://join/$token'));
      expect(message, contains('انضم'));
    });
  });

  group('resolveRedirect with invites', () {
    test('signed-out users may open /join', () {
      expect(
        resolveRedirect(
          location: AppRoutes.join,
          isAuthenticated: false,
          isResolved: true,
          needsDisplayName: false,
          onboardingSeen: true,
          hasPendingInvite: true,
        ),
        isNull,
      );
    });

    test('after auth, pending invite routes to /join', () {
      expect(
        resolveRedirect(
          location: AppRoutes.login,
          isAuthenticated: true,
          isResolved: true,
          needsDisplayName: false,
          onboardingSeen: true,
          hasPendingInvite: true,
        ),
        AppRoutes.join,
      );
    });

    test('after auth without pending invite goes to workspaces', () {
      expect(
        resolveRedirect(
          location: AppRoutes.login,
          isAuthenticated: true,
          isResolved: true,
          needsDisplayName: false,
          onboardingSeen: true,
        ),
        AppRoutes.workspaces,
      );
    });
  });
}
