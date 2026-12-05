import 'package:equatable/equatable.dart';

import 'billing_cycle.dart';
import 'decimals.dart';
import 'json_values.dart';

class Workspace extends Equatable {
  const Workspace({
    required this.id,
    required this.name,
    required this.kind,
    required this.budgetAmount,
    required this.spentAmount,
    required this.remainingBudget,
    required this.inviteCode,
    required this.billingCycle,
    this.inviteToken,
    this.renewalDay,
    this.activeMonth,
    this.alertLabel,
    this.pendingCount = 0,
    this.purchasedCount = 0,
    this.createdAt,
  });

  factory Workspace.fromJson(Map<String, dynamic> json) {
    final kind = json['type'] == 'one_time'
        ? WorkspaceKind.oneTime
        : WorkspaceKind.recurring;
    return Workspace(
      id: jsonString(json['id']),
      name: jsonString(json['name']),
      kind: kind,
      renewalDay: jsonInt(json['renewal_day']),
      activeMonth: jsonStringOrNull(json['active_month']),
      alertLabel: WorkspaceDraft.normalizeAlertLabel(
        jsonStringOrNull(json['alert_label']),
      ),
      budgetAmount: _money(json['budget_amount']),
      spentAmount: _money(json['spent_amount']),
      remainingBudget: _money(json['remaining_budget']),
      inviteCode: jsonString(json['invite_code']),
      inviteToken: jsonStringOrNull(json['invite_token']),
      billingCycle: jsonString(json['billing_cycle']),
      pendingCount: jsonInt(json['pending_count']) ?? 0,
      purchasedCount: jsonInt(json['purchased_count']) ?? 0,
      createdAt: jsonDate(json['created_at']),
    );
  }

  final String id;
  final String name;
  final WorkspaceKind kind;
  final int? renewalDay;
  final String? activeMonth;
  /// Custom alert button / push body text. Null or empty hides the button.
  final String? alertLabel;
  final String budgetAmount;
  final String spentAmount;
  final String remainingBudget;
  final String inviteCode;
  /// Unguessable deep-link token (Supabase). Null on Go-API fallback.
  final String? inviteToken;
  final String billingCycle;
  final int pendingCount;
  final int purchasedCount;
  final DateTime? createdAt;

  bool get isRecurring => kind == WorkspaceKind.recurring;

  bool get hasAlertLabel {
    final label = alertLabel?.trim();
    return label != null && label.isNotEmpty;
  }

  /// Mirrors Go `IsVisibleOnHome`: recurring always; one_time only in its cycle.
  bool isVisibleOnHome([DateTime? now]) {
    if (kind == WorkspaceKind.recurring) return true;
    final month = activeMonth;
    if (month == null || month.isEmpty) return false;
    final clock = now ?? DateTime.now().toUtc();
    return month == BillingCycle.fromDate(clock);
  }

  /// Share of the budget already spent, clamped to 0–1.
  double get spentFraction {
    final budget = Decimals.moneyToCents(budgetAmount);
    final spent = Decimals.moneyToCents(spentAmount);
    if (budget == null || spent == null || budget <= 0) return 0;
    final ratio = spent / budget;
    if (ratio < 0) return 0;
    if (ratio > 1) return 1;
    return ratio;
  }

  /// Percent of the budget still available, or null when there is no budget.
  int? get remainingPercent {
    final budget = Decimals.moneyToCents(budgetAmount);
    final remaining = Decimals.moneyToCents(remainingBudget);
    if (budget == null || remaining == null || budget <= 0) return null;
    return ((remaining / budget) * 100).round().clamp(0, 100);
  }

  Workspace copyWith({
    String? name,
    int? renewalDay,
    String? budgetAmount,
    String? spentAmount,
    String? remainingBudget,
    String? inviteToken,
    String? billingCycle,
    String? alertLabel,
    bool clearAlertLabel = false,
    int? pendingCount,
    int? purchasedCount,
  }) {
    return Workspace(
      id: id,
      name: name ?? this.name,
      kind: kind,
      renewalDay: renewalDay ?? this.renewalDay,
      activeMonth: activeMonth,
      alertLabel: clearAlertLabel ? null : (alertLabel ?? this.alertLabel),
      budgetAmount: budgetAmount ?? this.budgetAmount,
      spentAmount: spentAmount ?? this.spentAmount,
      remainingBudget: remainingBudget ?? this.remainingBudget,
      inviteCode: inviteCode,
      inviteToken: inviteToken ?? this.inviteToken,
      billingCycle: billingCycle ?? this.billingCycle,
      pendingCount: pendingCount ?? this.pendingCount,
      purchasedCount: purchasedCount ?? this.purchasedCount,
      createdAt: createdAt,
    );
  }

  static String _money(Object? value) {
    final text = jsonString(value, fallback: '0.00');
    return text.isEmpty ? '0.00' : text;
  }

  @override
  List<Object?> get props => [
        id,
        name,
        kind,
        renewalDay,
        activeMonth,
        alertLabel,
        budgetAmount,
        spentAmount,
        remainingBudget,
        inviteCode,
        inviteToken,
        billingCycle,
        pendingCount,
        purchasedCount,
        createdAt,
      ];
}

class WorkspaceMember extends Equatable {
  const WorkspaceMember({
    required this.userId,
    required this.displayName,
    this.joinedAt,
  });

  factory WorkspaceMember.fromJson(Map<String, dynamic> json) {
    return WorkspaceMember(
      userId: jsonString(json['user_id']),
      displayName: jsonString(json['display_name']),
      joinedAt: jsonDate(json['joined_at']),
    );
  }

  final String userId;
  final String displayName;
  final DateTime? joinedAt;

  @override
  List<Object?> get props => [userId, displayName, joinedAt];
}
