import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/app_exception.dart';
import '../../../core/supabase/supabase_provider.dart';
import '../data/supabase_notification_preferences_repository.dart';
import '../domain/notification_preferences.dart';

final notificationPreferencesRepositoryProvider =
    Provider<NotificationPreferencesRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client != null) {
    return SupabaseNotificationPreferencesRepository(client: client);
  }
  return MemoryNotificationPreferencesRepository();
});

final notificationPreferencesProvider = AsyncNotifierProvider<
    NotificationPreferencesController, NotificationPreferences>(
  NotificationPreferencesController.new,
);

class NotificationPreferencesController
    extends AsyncNotifier<NotificationPreferences> {
  NotificationPreferencesRepository get _repo =>
      ref.read(notificationPreferencesRepositoryProvider);

  @override
  Future<NotificationPreferences> build() => _repo.getMine();

  Future<void> setBudgetAlert(bool enabled) =>
      _patch(state.value?.copyWith(budgetAlert: enabled) ??
          NotificationPreferences.defaults().copyWith(budgetAlert: enabled));

  Future<void> setWeeklySummary(bool enabled) =>
      _patch(state.value?.copyWith(weeklySummary: enabled) ??
          NotificationPreferences.defaults()
              .copyWith(weeklySummary: enabled));

  Future<void> setNewOrder(bool enabled) =>
      _patch(state.value?.copyWith(newOrder: enabled) ??
          NotificationPreferences.defaults().copyWith(newOrder: enabled));

  Future<void> _patch(NotificationPreferences next) async {
    final previous = state.value;
    state = AsyncData(next);
    try {
      final saved = await _repo.updateMine(next);
      state = AsyncData(saved);
    } on AppException {
      if (previous != null) {
        state = AsyncData(previous);
      } else {
        state = const AsyncData(NotificationPreferences.defaults());
      }
      rethrow;
    } catch (error, stack) {
      if (previous != null) {
        state = AsyncData(previous);
      }
      state = AsyncError(error, stack);
      rethrow;
    }
  }
}
