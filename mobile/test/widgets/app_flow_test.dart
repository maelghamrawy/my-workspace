import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_workspace/features/auth/presentation/login_screen.dart';
import 'package:my_workspace/features/auth/presentation/name_setup_screen.dart';
import 'package:my_workspace/features/onboarding/presentation/onboarding_screen.dart';
import 'package:my_workspace/features/settings/presentation/settings_screen.dart';

import '../helpers/test_harness.dart';

void main() {
  setUpAll(initTestEnvironment);

  testWidgets('first launch without tokens lands on onboarding', (tester) async {
    await pumpApp(tester, repo: FakeAuthRepository());
    expect(find.byType(OnboardingScreen), findsOneWidget);
  });

  testWidgets('returning signed-out user lands on login', (tester) async {
    await pumpApp(tester, repo: FakeAuthRepository(), onboardingSeen: true);
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('signed-in user without a name is asked for one', (tester) async {
    final repo = FakeAuthRepository(
      signedIn: true,
      user: testUserNoName,
    );
    await pumpApp(tester, repo: repo);

    expect(find.byType(NameSetupScreen), findsOneWidget);
    expect(find.text('How should we call you?'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), 'Samira');
    await tester.tap(find.text('Continue'));
    await settle(tester);

    expect(find.byType(NameSetupScreen), findsNothing);
    expect(find.text('Hello, Samira'), findsOneWidget);
    expect(repo.user.displayName, 'Samira');
  });

  testWidgets('shell shows the four tabs', (tester) async {
    await pumpApp(tester, repo: FakeAuthRepository(signedIn: true));

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(find.text('Workspaces'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Reports'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.byIcon(Icons.grid_view_rounded), findsWidgets);
    expect(find.text('Hello, Sam'), findsOneWidget);
    expect(find.byType(CircleAvatar), findsNothing);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('tabs navigate between placeholder screens', (tester) async {
    await pumpApp(tester, repo: FakeAuthRepository(signedIn: true));

    await tester.tap(find.text('Reports'));
    await settle(tester);
    expect(find.text('Monthly spending reports will show up here.'),
        findsOneWidget);

    await tester.tap(find.text('Pending'));
    await settle(tester);
    expect(find.text('Items you still need to buy will show up here.'),
        findsOneWidget);
  });

  testWidgets('switching language in Settings flips direction at runtime',
      (tester) async {
    await pumpApp(tester, repo: FakeAuthRepository(signedIn: true));

    await tester.tap(find.text('Settings'));
    await settle(tester);
    final settings = find.byType(SettingsScreen);
    expect(Directionality.of(tester.element(settings)), TextDirection.ltr);

    await tester.tap(find.text('العربية'));
    await settle(tester);

    expect(Directionality.of(tester.element(settings)), TextDirection.rtl);
    expect(find.text('المساحات'), findsOneWidget);
    expect(find.text('التقارير'), findsOneWidget);

    await tester.tap(find.text('English'));
    await settle(tester);
    expect(Directionality.of(tester.element(settings)), TextDirection.ltr);
  });

  testWidgets('theme can be switched to dark in Settings', (tester) async {
    await pumpApp(tester, repo: FakeAuthRepository(signedIn: true));

    await tester.tap(find.text('Settings'));
    await settle(tester);
    await tester.tap(find.text('Dark'));
    await settle(tester);

    final context = tester.element(find.byType(SettingsScreen));
    expect(Theme.of(context).brightness, Brightness.dark);
    expect(Theme.of(context).colorScheme.primary, const Color(0xFF4EDEA3));
  });
}
