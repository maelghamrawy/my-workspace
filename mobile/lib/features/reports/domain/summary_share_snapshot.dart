import '../../shopping/domain/decimals.dart';
import 'report_models.dart';

/// One workspace row on the shareable summary card.
class SummaryWorkspaceSlice {
  const SummaryWorkspaceSlice({
    required this.name,
    required this.spentCents,
    required this.budgetCents,
    required this.percentOfTotal,
  });

  final String name;
  final int spentCents;
  final int budgetCents;

  /// Share of month spend (0–100). Zero when total spend is zero.
  final int percentOfTotal;
}

/// A top consumption item on the shareable summary card.
class SummaryTopItem {
  const SummaryTopItem({
    required this.name,
    required this.spendCents,
    required this.percentOfTotal,
  });

  final String name;
  final int spendCents;

  /// Share of month item spend (0–100).
  final int percentOfTotal;
}

/// Immutable view of a month ready to render as a branded share image.
class SummaryShareSnapshot {
  const SummaryShareSnapshot({
    required this.cycle,
    required this.monthLabel,
    required this.totals,
    required this.workspaces,
    required this.topItems,
    required this.hideAmounts,
    required this.arabic,
  });

  factory SummaryShareSnapshot.fromReports({
    required String cycle,
    required ReportSummary? summary,
    required ConsumptionReport? consumption,
    required bool hideAmounts,
    required bool arabic,
  }) {
    final rows = summary?.rows ?? const <ReportCycleRow>[];
    final totals = MonthTotals.of(rows);
    final workspaces = <SummaryWorkspaceSlice>[
      for (final row in rows)
        SummaryWorkspaceSlice(
          name: row.workspaceName,
          spentCents: Decimals.moneyToCents(row.spentAmount) ?? 0,
          budgetCents: Decimals.moneyToCents(row.budgetAmount) ?? 0,
          percentOfTotal: _percentOf(
            Decimals.moneyToCents(row.spentAmount) ?? 0,
            totals.spentCents,
          ),
        ),
    ]..sort((a, b) => b.spentCents.compareTo(a.spentCents));

    final items = [...?consumption?.items]
      ..sort((a, b) => b.spendCents.compareTo(a.spendCents));
    final itemSpendTotal = items.fold<int>(0, (sum, item) => sum + item.spendCents);
    final topItems = [
      for (final item in items.take(3))
        SummaryTopItem(
          name: item.name,
          spendCents: item.spendCents,
          percentOfTotal: _percentOf(item.spendCents, itemSpendTotal),
        ),
    ];

    return SummaryShareSnapshot(
      cycle: cycle,
      monthLabel: formatBillingMonth(cycle, arabic: arabic),
      totals: totals,
      workspaces: workspaces,
      topItems: topItems,
      hideAmounts: hideAmounts,
      arabic: arabic,
    );
  }

  final String cycle;
  final String monthLabel;
  final MonthTotals totals;
  final List<SummaryWorkspaceSlice> workspaces;
  final List<SummaryTopItem> topItems;
  final bool hideAmounts;
  final bool arabic;

  static int _percentOf(int part, int whole) {
    if (whole <= 0 || part <= 0) return 0;
    return ((part / whole) * 100).round();
  }
}
