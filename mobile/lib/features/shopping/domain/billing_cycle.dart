import 'decimals.dart';

final _month = RegExp(r'^(\d{4})-(\d{2})$');

/// `YYYY-MM` cycles used by workspaces, orders, and the month stepper.
abstract final class BillingCycle {
  static bool isValid(String value) => toDate(value) != null;

  static String fromDate(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    return '${date.year}-$month';
  }

  static DateTime? toDate(String cycle) {
    final match = _month.firstMatch(cycle);
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    if (month < 1 || month > 12) return null;
    return DateTime(year, month);
  }

  static String shift(String cycle, int months) {
    final date = toDate(cycle);
    if (date == null) return cycle;
    final shifted = DateTime(date.year, date.month + months);
    return fromDate(shifted);
  }
}

/// Create-workspace rules from the API contract.
class WorkspaceDraft {
  const WorkspaceDraft.recurring({
    required this.name,
    required this.renewalDay,
    this.budgetAmount = '',
    this.alertLabel = '',
  })  : type = WorkspaceKind.recurring,
        activeMonth = null;

  const WorkspaceDraft.oneTime({
    required this.name,
    required this.activeMonth,
    this.budgetAmount = '',
    this.alertLabel = '',
  })  : type = WorkspaceKind.oneTime,
        renewalDay = null;

  static const maxAlertLabelLength = 60;

  final String name;
  final WorkspaceKind type;
  final int? renewalDay;
  final String? activeMonth;
  final String budgetAmount;
  final String alertLabel;

  /// Trimmed alert text, or null when blank.
  String? get normalizedAlertLabel => normalizeAlertLabel(alertLabel);

  static String? normalizeAlertLabel(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    return trimmed;
  }

  bool get isValid {
    if (name.trim().isEmpty || name.trim().length > 160) return false;
    if (budgetAmount.trim().isNotEmpty &&
        Decimals.moneyToCents(budgetAmount.trim()) == null) {
      return false;
    }
    final alert = alertLabel.trim();
    if (alert.length > maxAlertLabelLength) return false;
    switch (type) {
      case WorkspaceKind.recurring:
        final day = renewalDay;
        return day != null && day >= 1 && day <= 31;
      case WorkspaceKind.oneTime:
        final month = activeMonth;
        return month != null && BillingCycle.isValid(month);
    }
  }
}

enum WorkspaceKind { recurring, oneTime }
