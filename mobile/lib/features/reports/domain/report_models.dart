import 'package:equatable/equatable.dart';

import '../../shopping/domain/decimals.dart';
import '../../shopping/domain/json_values.dart';

enum ReportExportKind { pdf, xlsx }

/// One workspace's figures for a single billing cycle.
class ReportCycleRow extends Equatable {
  const ReportCycleRow({
    required this.workspaceId,
    required this.workspaceName,
    required this.type,
    required this.billingCycle,
    required this.budgetAmount,
    required this.spentAmount,
    required this.orderCount,
  });

  final String workspaceId;
  final String workspaceName;
  final String type;
  final String billingCycle;
  final String budgetAmount;
  final String spentAmount;
  final int orderCount;

  bool get isOneTime => type == 'one_time';

  @override
  List<Object?> get props => [
        workspaceId,
        workspaceName,
        type,
        billingCycle,
        budgetAmount,
        spentAmount,
        orderCount,
      ];
}

class ReportWorkspace extends Equatable {
  const ReportWorkspace({
    required this.workspaceId,
    required this.workspaceName,
    required this.type,
    required this.cycles,
  });

  factory ReportWorkspace.fromJson(Map<String, dynamic> json) {
    return ReportWorkspace(
      workspaceId: jsonString(json['workspace_id']),
      workspaceName: jsonString(json['workspace_name']),
      type: jsonString(json['type']),
      cycles: [
        for (final cycle in jsonMapList(json['cycles']))
          ReportCycleRow(
            workspaceId: jsonString(json['workspace_id']),
            workspaceName: jsonString(json['workspace_name']),
            type: jsonString(json['type']),
            billingCycle: jsonString(cycle['billing_cycle']),
            budgetAmount: jsonString(cycle['budget_amount'], fallback: '0.00'),
            spentAmount: jsonString(cycle['spent_amount'], fallback: '0.00'),
            orderCount: jsonInt(cycle['order_count']) ?? 0,
          ),
      ],
    );
  }

  final String workspaceId;
  final String workspaceName;
  final String type;
  final List<ReportCycleRow> cycles;

  @override
  List<Object?> get props => [workspaceId, workspaceName, type, cycles];
}

/// `GET /reports/summary` for a `from`/`to` range of `YYYY-MM` cycles.
class ReportSummary extends Equatable {
  const ReportSummary({
    required this.from,
    required this.to,
    required this.workspaces,
  });

  factory ReportSummary.fromJson(Map<String, dynamic> json) {
    return ReportSummary(
      from: jsonString(json['from']),
      to: jsonString(json['to']),
      workspaces: [
        for (final item in jsonMapList(json['workspaces']))
          ReportWorkspace.fromJson(item),
      ],
    );
  }

  final String from;
  final String to;
  final List<ReportWorkspace> workspaces;

  /// Rows for the requested range. A workspace with no cycles still appears
  /// so an ended one-time space is not dropped from the month.
  List<ReportCycleRow> get rows {
    final flattened = <ReportCycleRow>[];
    for (final workspace in workspaces) {
      if (workspace.cycles.isEmpty) {
        flattened.add(
          ReportCycleRow(
            workspaceId: workspace.workspaceId,
            workspaceName: workspace.workspaceName,
            type: workspace.type,
            billingCycle: from,
            budgetAmount: '0.00',
            spentAmount: '0.00',
            orderCount: 0,
          ),
        );
        continue;
      }
      flattened.addAll(workspace.cycles);
    }
    return flattened;
  }

  @override
  List<Object?> get props => [from, to, workspaces];
}

class ConsumptionItem extends Equatable {
  const ConsumptionItem({
    required this.name,
    required this.quantityTotal,
    required this.spendTotal,
    required this.purchaseCount,
    required this.workspaceId,
    required this.workspaceName,
  });

  factory ConsumptionItem.fromJson(Map<String, dynamic> json) {
    return ConsumptionItem(
      name: jsonString(json['name']),
      quantityTotal: jsonString(json['quantity_total'], fallback: '0'),
      spendTotal: jsonString(json['spend_total'], fallback: '0.00'),
      purchaseCount: jsonInt(json['purchase_count']) ?? 0,
      workspaceId: jsonString(json['workspace_id']),
      workspaceName: jsonString(json['workspace_name']),
    );
  }

  final String name;
  final String quantityTotal;
  final String spendTotal;
  final int purchaseCount;
  final String workspaceId;
  final String workspaceName;

  int get spendCents => Decimals.moneyToCents(spendTotal) ?? 0;

  @override
  List<Object?> get props => [
        name,
        quantityTotal,
        spendTotal,
        purchaseCount,
        workspaceId,
        workspaceName,
      ];
}

class ConsumptionReport extends Equatable {
  const ConsumptionReport({
    required this.billingCycle,
    required this.items,
  });

  factory ConsumptionReport.fromJson(Map<String, dynamic> json) {
    return ConsumptionReport(
      billingCycle: jsonString(json['billing_cycle']),
      items: [
        for (final item in jsonMapList(json['items']))
          ConsumptionItem.fromJson(item),
      ],
    );
  }

  final String billingCycle;
  final List<ConsumptionItem> items;

  @override
  List<Object?> get props => [billingCycle, items];
}

class ReportFile extends Equatable {
  const ReportFile({
    required this.bytes,
    required this.filename,
    required this.mimeType,
  });

  final List<int> bytes;
  final String filename;
  final String mimeType;

  @override
  List<Object?> get props => [bytes, filename, mimeType];
}

/// Totals across every workspace row in a summary, recurring and one-time.
class MonthTotals extends Equatable {
  const MonthTotals({
    required this.spentCents,
    required this.budgetCents,
    required this.orderCount,
  });

  factory MonthTotals.of(Iterable<ReportCycleRow> rows) {
    var spent = 0;
    var budget = 0;
    var orders = 0;
    for (final row in rows) {
      spent += Decimals.moneyToCents(row.spentAmount) ?? 0;
      budget += Decimals.moneyToCents(row.budgetAmount) ?? 0;
      orders += row.orderCount;
    }
    return MonthTotals(
      spentCents: spent,
      budgetCents: budget,
      orderCount: orders,
    );
  }

  final int spentCents;
  final int budgetCents;
  final int orderCount;

  int get remainingCents => budgetCents - spentCents;

  int get spentPercent => budgetCents <= 0
      ? 0
      : ((spentCents / budgetCents) * 100).round();

  double get spentFraction {
    if (budgetCents <= 0 || spentCents <= 0) return 0;
    final ratio = spentCents / budgetCents;
    if (ratio > 1) return 1;
    return ratio;
  }

  @override
  List<Object?> get props => [spentCents, budgetCents, orderCount];
}

/// Highest spend and most frequent product in a consumption report.
class ConsumptionHighlights extends Equatable {
  const ConsumptionHighlights({this.mostExpensive, this.mostFrequent});

  factory ConsumptionHighlights.of(List<ConsumptionItem> items) {
    if (items.isEmpty) return const ConsumptionHighlights();
    var expensive = items.first;
    var frequent = items.first;
    for (final item in items.skip(1)) {
      if (item.spendCents > expensive.spendCents) expensive = item;
      if (item.purchaseCount > frequent.purchaseCount) frequent = item;
    }
    return ConsumptionHighlights(
      mostExpensive: expensive,
      mostFrequent: frequent,
    );
  }

  final ConsumptionItem? mostExpensive;
  final ConsumptionItem? mostFrequent;

  @override
  List<Object?> get props => [mostExpensive, mostFrequent];
}

const _englishMonths = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const _arabicMonths = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

/// Month title for the stepper. Avoids locale-data init so tests and RTL
/// builds render the same labels the Stitch screens use.
String formatBillingMonth(String cycle, {required bool arabic}) {
  final match = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(cycle);
  if (match == null) return cycle;
  final month = int.parse(match.group(2)!);
  if (month < 1 || month > 12) return cycle;
  final names = arabic ? _arabicMonths : _englishMonths;
  return '${names[month - 1]} ${match.group(1)}';
}

/// `Content-Disposition` filename, or [fallback] when the header is absent.
String reportAttachmentName(String? header, String fallback) {
  if (header == null || header.isEmpty) return fallback;
  final index = header.toLowerCase().indexOf('filename=');
  if (index < 0) return fallback;
  var name = header.substring(index + 'filename='.length).trim();
  if (name.startsWith('"')) {
    final end = name.indexOf('"', 1);
    name = end > 1 ? name.substring(1, end) : name.substring(1);
  } else {
    final end = name.indexOf(';');
    if (end >= 0) name = name.substring(0, end);
  }
  name = name.trim();
  return name.isEmpty ? fallback : name;
}
