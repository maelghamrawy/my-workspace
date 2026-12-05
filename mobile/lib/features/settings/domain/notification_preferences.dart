/// Per-user engagement notification toggles (Supabase `notification_preferences`).
class NotificationPreferences {
  const NotificationPreferences({
    required this.budgetAlert,
    required this.weeklySummary,
    required this.newOrder,
  });

  const NotificationPreferences.defaults()
      : budgetAlert = true,
        weeklySummary = true,
        newOrder = true;

  final bool budgetAlert;
  final bool weeklySummary;
  final bool newOrder;

  NotificationPreferences copyWith({
    bool? budgetAlert,
    bool? weeklySummary,
    bool? newOrder,
  }) {
    return NotificationPreferences(
      budgetAlert: budgetAlert ?? this.budgetAlert,
      weeklySummary: weeklySummary ?? this.weeklySummary,
      newOrder: newOrder ?? this.newOrder,
    );
  }

  factory NotificationPreferences.fromJson(Map<String, dynamic> json) {
    return NotificationPreferences(
      budgetAlert: json['budget_alert'] as bool? ?? true,
      weeklySummary: json['weekly_summary'] as bool? ?? true,
      newOrder: json['new_order'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'budget_alert': budgetAlert,
        'weekly_summary': weeklySummary,
        'new_order': newOrder,
      };

  @override
  bool operator ==(Object other) {
    return other is NotificationPreferences &&
        other.budgetAlert == budgetAlert &&
        other.weeklySummary == weeklySummary &&
        other.newOrder == newOrder;
  }

  @override
  int get hashCode => Object.hash(budgetAlert, weeklySummary, newOrder);
}

abstract class NotificationPreferencesRepository {
  Future<NotificationPreferences> getMine();

  Future<NotificationPreferences> updateMine(NotificationPreferences prefs);
}
