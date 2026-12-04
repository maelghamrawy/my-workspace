import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_workspace/core/l10n/app_locales.dart';
import 'package:my_workspace/features/auth/presentation/login_screen.dart';
import 'package:my_workspace/features/home/presentation/home_screen.dart';
import 'package:my_workspace/features/reports/domain/report_models.dart';
import 'package:my_workspace/features/reports/presentation/reports_controller.dart';
import 'package:my_workspace/features/reports/presentation/reports_screen.dart';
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
  ],
);

void main() {
  setUpAll(initTestEnvironment);

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    final brightness =
        mode == ThemeMode.dark ? Brightness.dark : Brightness.light;

    testWidgets(
      'ReportsScreen pumps without errors in ${mode.name} theme',
      (tester) async {
        final reports = FakeReportsRepository(
          summaryResult: _summary,
          consumptionResult: _consumption,
        );

        await pumpScreen(
          tester,
          const ReportsScreen(),
          themeMode: mode,
          reports: reports,
          extra: [
            reportClockProvider.overrideWithValue(() => DateTime(2026, 11, 30)),
          ],
        );

        expect(tester.takeException(), isNull);
        expect(find.text('Reports'), findsOneWidget);
        expect(find.text('Groceries'), findsWidgets);
        final context = tester.element(find.byType(ReportsScreen));
        expect(Theme.of(context).brightness, brightness);
      },
    );

    testWidgets(
      'Login + Home + Settings smoke in ${mode.name} theme',
      (tester) async {
        await pumpScreen(
          tester,
          const LoginScreen(),
          themeMode: mode,
        );
        expect(tester.takeException(), isNull);
        expect(
          Theme.of(tester.element(find.byType(LoginScreen))).brightness,
          brightness,
        );

        await pumpScreen(
          tester,
          const HomeScreen(),
          themeMode: mode,
          repo: FakeAuthRepository(signedIn: true),
        );
        expect(tester.takeException(), isNull);
        expect(
          Theme.of(tester.element(find.byType(HomeScreen))).brightness,
          brightness,
        );

        await pumpScreen(
          tester,
          const SettingsScreen(),
          themeMode: mode,
          locale: AppLocales.english,
          repo: FakeAuthRepository(signedIn: true),
        );
        expect(tester.takeException(), isNull);
        expect(
          Theme.of(tester.element(find.byType(SettingsScreen))).brightness,
          brightness,
        );
      },
    );

    testWidgets(
      'ReportsScreen Arabic locale smoke in ${mode.name} theme',
      (tester) async {
        final reports = FakeReportsRepository(
          summaryResult: _summary,
          consumptionResult: _consumption,
        );
        await pumpScreen(
          tester,
          const ReportsScreen(),
          locale: AppLocales.arabic,
          themeMode: mode,
          reports: reports,
          extra: [
            reportClockProvider.overrideWithValue(() => DateTime(2026, 11, 30)),
          ],
        );
        expect(tester.takeException(), isNull);
        expect(find.text('التقارير'), findsOneWidget);
        final context = tester.element(find.byType(ReportsScreen));
        expect(Directionality.of(context), TextDirection.rtl);
        expect(Theme.of(context).brightness, brightness);
      },
    );
  }

  testWidgets('full App can toggle light then dark without errors',
      (tester) async {
    await pumpApp(
      tester,
      repo: FakeAuthRepository(signedIn: true),
      reports: FakeReportsRepository(
        summaryResult: _summary,
        consumptionResult: _consumption,
      ),
      extra: [
        reportClockProvider.overrideWithValue(() => DateTime(2026, 11, 30)),
      ],
    );
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Settings'));
    await settle(tester);
    await tester.tap(find.text('Dark'));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(
      Theme.of(tester.element(find.byType(SettingsScreen))).brightness,
      Brightness.dark,
    );

    await tester.tap(find.text('Light'));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(
      Theme.of(tester.element(find.byType(SettingsScreen))).brightness,
      Brightness.light,
    );

    await tester.tap(find.text('Reports'));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.byType(ReportsScreen), findsOneWidget);
  });
}
