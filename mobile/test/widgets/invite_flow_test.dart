import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_workspace/features/home/presentation/home_screen.dart';
import 'package:my_workspace/features/invites/invite_share.dart';
import 'package:my_workspace/features/invites/invite_share_sheet.dart';
import 'package:my_workspace/features/invites/join_invite_screen.dart';
import 'package:my_workspace/features/shopping/domain/billing_cycle.dart';
import 'package:my_workspace/features/shopping/domain/workspace.dart';

import '../helpers/fake_shopping_repository.dart';
import '../helpers/test_harness.dart';

const _token =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

const _workspace = Workspace(
  id: 'ws-1',
  name: 'Groceries',
  kind: WorkspaceKind.recurring,
  renewalDay: 28,
  budgetAmount: '4000.00',
  spentAmount: '0.00',
  remainingBudget: '4000.00',
  inviteCode: 'HOME7K2A',
  inviteToken: _token,
  billingCycle: '2026-12',
);

void main() {
  setUpAll(initTestEnvironment);

  testWidgets('join screen shows sign-in prompt when signed out',
      (tester) async {
    await pumpScreen(
      tester,
      const JoinInviteScreen(initialToken: _token),
      repo: FakeAuthRepository(signedIn: false),
    );

    expect(find.textContaining('Sign in'), findsWidgets);
    expect(find.textContaining('invite link'), findsOneWidget);
  });

  testWidgets('join screen auto-joins with token when signed in',
      (tester) async {
    final shopping = FakeShoppingRepository();
    await pumpScreen(
      tester,
      const JoinInviteScreen(initialToken: _token),
      repo: FakeAuthRepository(signedIn: true),
      shopping: shopping,
    );
    await tester.pumpAndSettle();

    expect(shopping.home.any((w) => w.inviteToken == _token), isTrue);
  });

  testWidgets('invite share sheet shows WhatsApp and skip on onboarding',
      (tester) async {
    var skipped = false;
    await pumpScreen(
      tester,
      Scaffold(
        body: InviteShareSheet(
          workspace: _workspace,
          share: InviteShare(
            canLaunch: (_) async => false,
            shareSheet: (_) async {},
          ),
          titleKey: 'inviteOnboarding.title',
          showSkip: true,
          onSkip: () => skipped = true,
        ),
      ),
    );

    expect(find.text('Invite someone'), findsOneWidget);
    expect(find.text('Share on WhatsApp'), findsOneWidget);
    expect(find.text('Reset invite link'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(skipped, isTrue);
  });

  testWidgets('Arabic invite onboarding strings render', (tester) async {
    await pumpScreen(
      tester,
      Scaffold(
        body: InviteShareSheet(
          workspace: _workspace,
          share: InviteShare(
            canLaunch: (_) async => false,
            shareSheet: (_) async {},
          ),
          titleKey: 'inviteOnboarding.title',
          showSkip: true,
        ),
      ),
      locale: const Locale('ar', 'EG'),
    );

    expect(find.text('ادعُ شخصاً'), findsOneWidget);
    expect(find.text('مشاركة عبر واتساب'), findsOneWidget);
    expect(find.text('إعادة تعيين رابط الدعوة'), findsOneWidget);
    expect(find.text('تخطي'), findsOneWidget);
  });

  testWidgets('creating the first workspace offers invite onboarding',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final shopping = FakeShoppingRepository();
    await pumpScreen(
      tester,
      const HomeScreen(),
      repo: FakeAuthRepository(signedIn: true),
      shopping: shopping,
    );

    await tester.tap(find.text('New workspace'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'Home');
    await tester.ensureVisible(find.text('Create workspace'));
    await tester.tap(find.text('Create workspace'));
    await settle(tester);

    expect(find.text('Invite someone'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);

    await tester.tap(find.text('Skip'));
    await settle(tester);
    expect(find.text('Invite someone'), findsNothing);
  });
}
