import 'package:flutter_test/flutter_test.dart';
import 'package:my_workspace/core/invites/invite_link.dart';
import 'package:my_workspace/core/invites/invite_link_config.dart';
import 'package:my_workspace/core/router/app_redirect.dart';
import 'package:my_workspace/core/router/app_routes.dart';

void main() {
  const token =
      '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

  group('InviteLinks.parse', () {
    test('parses custom scheme path token', () {
      final uri = Uri.parse('bayt://join/$token');
      expect(InviteLinks.parse(uri), InviteCredential.token(token));
    });

    test('parses https join path token', () {
      final uri = Uri.parse(
        'https://${InviteLinkConfig.appLinkHost}/join/$token',
      );
      expect(InviteLinks.parse(uri), InviteCredential.token(token));
    });

    test('parses code query fallback', () {
      final uri = Uri.parse('bayt://join?code=HOME7K2A');
      expect(InviteLinks.parse(uri), const InviteCredential.code('HOME7K2A'));
    });

    test('rejects unrelated schemes', () {
      expect(InviteLinks.parse(Uri.parse('mailto:a@b.c')), isNull);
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
