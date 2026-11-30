import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_workspace/core/network/app_exception.dart';
import 'package:my_workspace/features/reports/domain/report_models.dart';
import 'package:my_workspace/features/reports/presentation/reports_controller.dart';
import 'package:my_workspace/features/shopping/domain/billing_cycle.dart';

import '../../helpers/fake_reports_repository.dart';

const _groceries = ReportWorkspace(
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
);

const _trip = ReportWorkspace(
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
);

const _ended = ReportWorkspace(
  workspaceId: 'ws-3',
  workspaceName: 'Old picnic',
  type: 'one_time',
  cycles: [],
);

void main() {
  test('summary rows keep an ended one-time workspace with no cycles', () {
    const summary = ReportSummary(
      from: '2026-11',
      to: '2026-11',
      workspaces: [_groceries, _ended],
    );
    expect(summary.rows, hasLength(2));
    expect(summary.rows.last.workspaceName, 'Old picnic');
    expect(summary.rows.last.spentAmount, '0.00');
  });

  test('month totals add recurring and one-time spend', () {
    const summary = ReportSummary(
      from: '2026-11',
      to: '2026-11',
      workspaces: [_groceries, _trip],
    );
    final totals = MonthTotals.of(summary.rows);
    expect(totals.spentCents, 235000);
    expect(totals.budgetCents, 600000);
    expect(totals.orderCount, 17);
    expect(totals.remainingCents, 365000);
    expect(totals.spentPercent, 39);
  });

  test('consumption highlights pick spend and frequency', () {
    const items = [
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
        quantityTotal: '3',
        spendTotal: '570.00',
        purchaseCount: 3,
        workspaceId: 'ws-1',
        workspaceName: 'Groceries',
      ),
    ];
    final highlights = ConsumptionHighlights.of(items);
    expect(highlights.mostExpensive?.name, 'Chicken');
    expect(highlights.mostFrequent?.name, 'Milk');
    expect(formatBillingMonth('2026-11', arabic: false), 'November 2026');
    expect(formatBillingMonth('2026-11', arabic: true), 'نوفمبر 2026');
  });

  test('attachment name falls back when the header is missing', () {
    expect(reportAttachmentName(null, 'report.pdf'), 'report.pdf');
    expect(
      reportAttachmentName(
        'attachment; filename="report-2026-11-2026-11.pdf"',
        'fallback.pdf',
      ),
      'report-2026-11-2026-11.pdf',
    );
  });

  test('fromJson reads the summary and consumption payloads', () {
    final summary = ReportSummary.fromJson({
      'from': '2026-11',
      'to': '2026-11',
      'workspaces': [
        {
          'workspace_id': 'ws-1',
          'workspace_name': 'Groceries',
          'type': 'recurring',
          'cycles': [
            {
              'billing_cycle': '2026-11',
              'budget_amount': '500.00',
              'spent_amount': '132.50',
              'order_count': 8,
            },
          ],
        },
      ],
    });
    expect(summary.rows.single.spentAmount, '132.50');
    expect(summary.rows.single.orderCount, 8);

    final consumption = ConsumptionReport.fromJson({
      'billing_cycle': '2026-11',
      'items': [
        {
          'name': 'Milk',
          'quantity_total': '2.000',
          'spend_total': '40.00',
          'purchase_count': 2,
          'workspace_id': 'ws-1',
          'workspace_name': 'Groceries',
        },
      ],
    });
    expect(consumption.items.single.purchaseCount, 2);
  });

  test('controller loads a month, blocks the future, and shares an export', () async {
    final repo = FakeReportsRepository(
      summaryResult: const ReportSummary(
        from: '2026-11',
        to: '2026-11',
        workspaces: [_groceries, _trip],
      ),
      consumptionResult: const ConsumptionReport(
        billingCycle: '2026-11',
        items: [
          ConsumptionItem(
            name: 'Milk',
            quantityTotal: '1',
            spendTotal: '10.00',
            purchaseCount: 1,
            workspaceId: 'ws-1',
            workspaceName: 'Groceries',
          ),
        ],
      ),
    );
    final share = RecordingShareGateway();
    final container = ProviderContainer(
      overrides: [
        reportsRepositoryProvider.overrideWithValue(repo),
        reportShareGatewayProvider.overrideWithValue(share),
        reportClockProvider.overrideWithValue(() => DateTime(2026, 11, 30)),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(reportsControllerProvider.notifier);
    await notifier.load();
    final loaded = container.read(reportsControllerProvider);
    expect(loaded.loading, isFalse);
    expect(loaded.error, isNull);
    expect(loaded.summary?.rows, hasLength(2));
    expect(repo.lastFrom, '2026-11');
    expect(repo.lastCycle, '2026-11');

    await notifier.shift(1);
    expect(container.read(reportsControllerProvider).cycle, '2026-11');

    await notifier.shift(-1);
    expect(container.read(reportsControllerProvider).cycle, '2026-10');
    expect(repo.lastCycle, '2026-10');

    await notifier.export(ReportExportKind.pdf);
    expect(repo.lastExport, ReportExportKind.pdf);
    expect(share.last?.filename, 'report-2026-10-2026-10.pdf');
    expect(container.read(reportsControllerProvider).exporting, isNull);

    repo.exportError = const AppException(
      type: AppExceptionType.server,
      code: 'export_failed',
      message: 'nope',
    );
    await notifier.export(ReportExportKind.xlsx);
    expect(
      container.read(reportsControllerProvider).exportError?.code,
      'export_failed',
    );
  });

  test('controller surfaces a load failure', () async {
    final repo = FakeReportsRepository(
      error: const AppException(
        type: AppExceptionType.network,
        code: 'network_error',
        message: 'offline',
      ),
    );
    final container = ProviderContainer(
      overrides: [
        reportsRepositoryProvider.overrideWithValue(repo),
        reportClockProvider.overrideWithValue(() => DateTime(2026, 11, 1)),
      ],
    );
    addTearDown(container.dispose);
    await container.read(reportsControllerProvider.notifier).load();
    expect(
      container.read(reportsControllerProvider).error?.type,
      AppExceptionType.network,
    );
    expect(BillingCycle.shift('2026-11', -1), '2026-10');
  });
}
