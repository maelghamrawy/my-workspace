import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_workspace/core/l10n/app_locales.dart';
import 'package:my_workspace/core/network/app_exception.dart';
import 'package:my_workspace/features/auth/presentation/login_screen.dart';
import 'package:my_workspace/features/reports/domain/report_models.dart';
import 'package:my_workspace/features/reports/presentation/reports_controller.dart';
import 'package:my_workspace/features/reports/presentation/reports_screen.dart';
import 'package:my_workspace/features/settings/domain/push_token_source.dart';
import 'package:my_workspace/features/settings/presentation/push_registrar.dart';
import 'package:my_workspace/features/settings/presentation/settings_screen.dart';

import '../helpers/fake_reports_repository.dart';
import '../helpers/test_harness.dart';

const _summary = ReportSummary(
  from: '2026-11',
  to: '2026-11',
  workspaces: [
    ReportWorkspace(
      workspaceId: 'ws-1',
      workspaceName: 'Groceries',
      type: 'recurring',
      cycles: [
        ReportCycleRow(
          workspaceId: 'ws-1',
          workspaceName: 'Groceries',
          type: 'recurring',
          billingCycle: '2026-11',
          budgetAmount: '4000.00',
          spentAmount: '1550.00',
          orderCount: 12,
        ),
      ],
    ),
    ReportWorkspace(
      workspaceId: 'ws-2',
      workspaceName: 'Summer trip',
      type: 'one_time',
      cycles: [
        ReportCycleRow(
          workspaceId: 'ws-2',
          workspaceName: 'Summer trip',
          type: 'one_time',
          billingCycle: '2026-11',
          budgetAmount: '2000.00',
          spentAmount: '800.00',
          orderCount: 5,
        ),
      ],
    ),
  ],
);

const _consumption = ConsumptionReport(
  billingCycle: '2026-11',
  items: [
    ConsumptionItem(
      name: 'Milk',
      quantityTotal: '6',
      spendTotal: '270.00',
      purchaseCount: 6,
      workspaceId: 'ws-1',
      workspaceName: 'Groceries',
    ),
    ConsumptionItem(
      name: 'Chicken',
      quantityTotal: '3.000',
      spendTotal: '570.00',
      purchaseCount: 3,
      workspaceId: 'ws-1',
      workspaceName: 'Groceries',
    ),
  ],
);

class _TokenSource implements PushTokenSource {
  _TokenSource(this.token);
  final String? token;

  @override
  Future<String?> readToken() async => token;
}

void main() {
  setUpAll(initTestEnvironment);

  testWidgets('reports lists both workspace kinds and has no images',
      (tester) async {
    final reports = FakeReportsRepository(
      summaryResult: _summary,
      consumptionResult: _consumption,
    );
    await pumpScreen(
      tester,
      const ReportsScreen(),
      reports: reports,
      extra: [
        reportClockProvider.overrideWithValue(() => DateTime(2026, 11, 30)),
      ],
    );

    expect(find.text('Groceries'), findsOneWidget);
    expect(find.text('Summer trip'), findsOneWidget);
    expect(find.text('Renews monthly'), findsOneWidget);
    expect(find.text('This month only'), findsOneWidget);
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.text('2,350.00'), findsOneWidget);
    expect(find.byType(CircleAvatar), findsNothing);
    expect(find.byType(Image), findsNothing);

    await tester.tap(find.text('Consumption'));
    await settle(tester);
    expect(find.text('Milk'), findsWidgets);
    expect(find.text('Chicken'), findsWidgets);
    expect(find.text('Highest spend'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('export shares a PDF and shows an error for Excel',
      (tester) async {
    final reports = FakeReportsRepository(summaryResult: _summary);
    final share = RecordingShareGateway();
    await pumpScreen(
      tester,
      const ReportsScreen(),
      reports: reports,
      share: share,
    );

    await tester.dragUntilVisible(
      find.byKey(const Key('export-pdf')),
      find.byType(ListView),
      const Offset(0, -200),
    );
    await settle(tester);
    await tester.tap(find.byKey(const Key('export-pdf')));
    await settle(tester);
    expect(share.last?.filename, contains('.pdf'));
    expect(reports.lastExport, ReportExportKind.pdf);

    reports.exportError = const AppException(
      type: AppExceptionType.server,
      code: 'export_failed',
      message: 'nope',
    );
    await tester.dragUntilVisible(
      find.byKey(const Key('export-xlsx')),
      find.byType(ListView),
      const Offset(0, -100),
    );
    await settle(tester);
    await tester.tap(find.byKey(const Key('export-xlsx')));
    await settle(tester);
    await tester.dragUntilVisible(
      find.text('Something went wrong on our side. Try again.'),
      find.byType(ListView),
      const Offset(0, 200),
    );
    await settle(tester);
    expect(find.text('Something went wrong on our side. Try again.'), findsOneWidget);
  });

  testWidgets('Arabic reports render RTL', (tester) async {
    await pumpScreen(
      tester,
      const ReportsScreen(),
      locale: AppLocales.arabic,
    );
    expect(
      Directionality.of(tester.element(find.byType(ReportsScreen))),
      TextDirection.rtl,
    );
    expect(find.text('مفيش صرف متسجل في الشهر ده.'), findsOneWidget);
  });

  testWidgets('settings saves the display name, theme, and locale',
      (tester) async {
    final repo = FakeAuthRepository(signedIn: true);
    await pumpApp(tester, repo: repo, onboardingSeen: true);

    await tester.tap(find.text('Settings'));
    await settle(tester);

    expect(find.text('Sam'), findsOneWidget);
    expect(find.text('sam@example.com'), findsOneWidget);
    expect(find.byType(CircleAvatar), findsNothing);
    expect(find.byType(Image), findsNothing);
    expect(
      find.text(
        'Notifications stay off until Firebase is configured on this device.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('settings-edit-name')));
    await settle(tester);
    await tester.enterText(find.byType(TextFormField), 'Samira');
    await tester.tap(find.byKey(const Key('settings-save-name')));
    await settle(tester);
    expect(repo.user.displayName, 'Samira');
    expect(find.text('Samira'), findsOneWidget);

    await tester.tap(find.text('Dark'));
    await settle(tester);
    expect(repo.user.theme, 'dark');

    await tester.tap(find.text('العربية'));
    await settle(tester);
    expect(repo.user.locale, 'ar-EG');
    expect(
      Directionality.of(tester.element(find.byType(SettingsScreen))),
      TextDirection.rtl,
    );
  });

  testWidgets('a device token is sent with the profile update', (tester) async {
    final repo = FakeAuthRepository(signedIn: true);
    await pumpScreen(
      tester,
      const SettingsScreen(),
      repo: repo,
      extra: [
        pushTokenSourceProvider.overrideWithValue(_TokenSource('fcm-device')),
      ],
    );

    expect(repo.lastFcmToken, 'fcm-device');
    expect(find.text('This device is registered for notifications.'), findsOneWidget);
  });

  testWidgets('sign out clears the session and opens login', (tester) async {
    final repo = FakeAuthRepository(signedIn: true);
    await pumpApp(
      tester,
      repo: repo,
      onboardingSeen: true,
    );

    await tester.tap(find.text('Settings'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.byKey(const Key('settings-sign-out')),
      200,
    );
    await tester.tap(find.byKey(const Key('settings-sign-out')));
    await settle(tester);

    expect(repo.signedIn, isFalse);
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('delete account confirms, deletes, and navigates to login',
      (tester) async {
    final repo = FakeAuthRepository(signedIn: true);
    await pumpApp(
      tester,
      repo: repo,
      onboardingSeen: true,
    );

    await tester.tap(find.text('Settings'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.byKey(const Key('settings-delete-account')),
      200,
    );
    await tester.tap(find.byKey(const Key('settings-delete-account')));
    await settle(tester);

    expect(find.text('Delete your account?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('settings-confirm-delete-account')));
    await settle(tester);

    expect(repo.deleted, isTrue);
    expect(repo.signedIn, isFalse);
    expect(find.byType(LoginScreen), findsOneWidget);
  });
}
