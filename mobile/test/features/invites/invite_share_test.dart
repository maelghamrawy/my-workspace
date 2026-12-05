import 'package:flutter_test/flutter_test.dart';
import 'package:my_workspace/features/invites/invite_share.dart';
import 'package:my_workspace/features/shopping/domain/billing_cycle.dart';
import 'package:my_workspace/features/shopping/domain/workspace.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  const workspace = Workspace(
    id: 'ws-1',
    name: 'Groceries',
    kind: WorkspaceKind.recurring,
    renewalDay: 1,
    budgetAmount: '100.00',
    spentAmount: '0.00',
    remainingBudget: '100.00',
    inviteCode: 'HOME7K2A',
    inviteToken:
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
    billingCycle: '2026-12',
  );

  test('WhatsApp launch receives encoded message; falls back when launch fails',
      () async {
    Uri? launched;
    String? shared;
    final share = InviteShare(
      canLaunch: (_) async => true,
      launchUrlFn: (uri, {LaunchMode mode = LaunchMode.platformDefault}) async {
        launched = uri;
        return false; // force fallback
      },
      shareSheet: (message) async {
        shared = message;
      },
    );

    await share.shareWhatsApp(workspace, 'en');

    expect(launched?.host, 'wa.me');
    expect(launched.toString(), contains(Uri.encodeComponent('Groceries')));
    expect(shared, contains('HOME7K2A'));
    expect(shared, contains('Join my'));
  });

  test('Arabic WhatsApp message uses Arabic copy', () async {
    String? shared;
    final share = InviteShare(
      canLaunch: (_) async => false,
      shareSheet: (message) async {
        shared = message;
      },
    );

    await share.shareWhatsApp(workspace, 'ar');
    expect(shared, contains('انضم'));
    expect(shared, contains('Groceries'));
    expect(shared, contains('HOME7K2A'));
  });
}
