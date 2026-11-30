import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_workspace/core/l10n/app_locales.dart';
import 'package:my_workspace/features/auth/presentation/login_screen.dart';
import 'package:my_workspace/features/onboarding/presentation/onboarding_screen.dart';

import '../helpers/test_harness.dart';

void main() {
  setUpAll(initTestEnvironment);

  group('OnboardingScreen', () {
    testWidgets('shows the first slide, skip, continue and dots', (tester) async {
      await pumpScreen(tester, const OnboardingScreen());

      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(find.text('Shop smarter together'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);
      expect(find.byIcon(Icons.kitchen_rounded), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('continue advances to the last slide', (tester) async {
      await pumpScreen(tester, const OnboardingScreen());

      await tester.tap(find.text('Continue'));
      await settle(tester);
      expect(find.text('Track your pantry'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await settle(tester);
      expect(find.text('Stay within budget'), findsOneWidget);
      expect(find.text('Get started'), findsOneWidget);
    });
  });

  group('LoginScreen', () {
    testWidgets('pumps with email, password and a sign-in button', (tester) async {
      await pumpScreen(tester, const LoginScreen());

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('Password'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
    });

    testWidgets('validates empty fields', (tester) async {
      await pumpScreen(tester, const LoginScreen());

      await tester.tap(find.text('Sign in'));
      await settle(tester);

      expect(find.text('Enter a valid email address.'), findsNothing);
      expect(find.text('This field is required.'), findsNWidgets(2));
    });
  });

  group('Directionality', () {
    testWidgets('Arabic renders RTL', (tester) async {
      await pumpScreen(
        tester,
        const LoginScreen(),
        locale: AppLocales.arabic,
      );
      final dir = Directionality.of(tester.element(find.byType(LoginScreen)));
      expect(dir, TextDirection.rtl);
      expect(find.text('أهلاً بعودتك'), findsOneWidget);
    });

    testWidgets('English renders LTR', (tester) async {
      await pumpScreen(tester, const LoginScreen());
      final dir = Directionality.of(tester.element(find.byType(LoginScreen)));
      expect(dir, TextDirection.ltr);
    });
  });
}
