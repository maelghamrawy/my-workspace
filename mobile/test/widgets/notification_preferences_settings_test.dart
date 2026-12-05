import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_workspace/core/l10n/app_locales.dart';
import 'package:my_workspace/features/settings/data/supabase_notification_preferences_repository.dart';
import 'package:my_workspace/features/settings/domain/notification_preferences.dart';
import 'package:my_workspace/features/settings/presentation/notification_preferences_controller.dart';
import 'package:my_workspace/features/settings/presentation/settings_screen.dart';

import '../helpers/test_harness.dart';

class _RecordingPrefsRepo implements NotificationPreferencesRepository {
  NotificationPreferences prefs = const NotificationPreferences.defaults();
  final updates = <NotificationPreferences>[];

  @override
  Future<NotificationPreferences> getMine() async => prefs;

  @override
  Future<NotificationPreferences> updateMine(
    NotificationPreferences next,
  ) async {
    updates.add(next);
    prefs = next;
    return prefs;
  }
}

void main() {
  setUpAll(initTestEnvironment);

  testWidgets('settings toggles save each notification preference (en)',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final repo = _RecordingPrefsRepo();
    await pumpScreen(
      tester,
      const SettingsScreen(),
      repo: FakeAuthRepository(signedIn: true),
      extra: [
        notificationPreferencesRepositoryProvider.overrideWithValue(repo),
      ],
    );

    expect(find.text('Alert types'), findsOneWidget);
    expect(find.text('Budget alerts'), findsOneWidget);
    expect(find.text('Weekly summary'), findsOneWidget);
    expect(find.text('New orders'), findsOneWidget);

    final budget = find.byKey(const Key('settings-notif-budget'));
    await tester.ensureVisible(budget);
    await settle(tester);
    await tester.tap(budget);
    await settle(tester);
    expect(repo.prefs.budgetAlert, isFalse);

    final weekly = find.byKey(const Key('settings-notif-weekly'));
    await tester.ensureVisible(weekly);
    await settle(tester);
    await tester.tap(weekly);
    await settle(tester);
    expect(repo.prefs.weeklySummary, isFalse);

    final newOrder = find.byKey(const Key('settings-notif-new-order'));
    await tester.ensureVisible(newOrder);
    await settle(tester);
    await tester.tap(newOrder);
    await settle(tester);
    expect(repo.prefs.newOrder, isFalse);

    expect(repo.updates, hasLength(3));
  });

  testWidgets('settings notification toggles render in Arabic', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final repo = _RecordingPrefsRepo();
    await pumpScreen(
      tester,
      const SettingsScreen(),
      locale: AppLocales.arabic,
      repo: FakeAuthRepository(signedIn: true),
      extra: [
        notificationPreferencesRepositoryProvider.overrideWithValue(repo),
      ],
    );

    expect(
      Directionality.of(tester.element(find.byType(SettingsScreen))),
      TextDirection.rtl,
    );
    expect(find.text('أنواع التنبيهات'), findsOneWidget);
    expect(find.text('تنبيهات الميزانية'), findsOneWidget);
    expect(find.text('ملخص أسبوعي'), findsOneWidget);
    expect(find.text('طلبات جديدة'), findsOneWidget);

    final budget = find.byKey(const Key('settings-notif-budget'));
    await tester.ensureVisible(budget);
    await settle(tester);
    await tester.tap(budget);
    await settle(tester);
    expect(repo.prefs.budgetAlert, isFalse);
  });

  test('memory fallback repository starts with defaults', () async {
    final memory = MemoryNotificationPreferencesRepository();
    expect(await memory.getMine(), const NotificationPreferences.defaults());
    final updated = await memory.updateMine(
      const NotificationPreferences.defaults().copyWith(newOrder: false),
    );
    expect(updated.newOrder, isFalse);
  });
}
