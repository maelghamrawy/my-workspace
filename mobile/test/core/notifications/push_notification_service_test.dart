import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_workspace/core/notifications/push_notification_service.dart';

void main() {
  group('PushNotificationService (unconfigured / no-op mode)', () {
    test('starts uninitialized and degrades gracefully when initialize fails', () async {
      final service = PushNotificationService(
        initializeApp: () => Future.error(StateError('Missing Firebase config')),
      );

      expect(service.isInitialized, isFalse);

      final initialized = await service.initialize();
      expect(initialized, isFalse);
      expect(service.isInitialized, isFalse);

      await service.dispose();
    });

    test('syncTokenWithBackend is a safe no-op when uninitialized', () async {
      final service = PushNotificationService(
        initializeApp: () => Future.error(StateError('Missing Firebase config')),
      );

      var callbackCalled = false;
      await service.syncTokenWithBackend((_) async {
        callbackCalled = true;
      });

      expect(callbackCalled, isFalse);
      await service.dispose();
    });

    test('foregroundMessages emits nothing and closes when uninitialized', () async {
      final service = PushNotificationService();

      final messages = await service.foregroundMessages.toList();
      expect(messages, isEmpty);

      await service.dispose();
    });

    test('pushNotificationServiceProvider creates and disposes cleanly', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final service = container.read(pushNotificationServiceProvider);
      expect(service, isA<PushNotificationService>());
      expect(service.isInitialized, isFalse);
    });
  });
}
