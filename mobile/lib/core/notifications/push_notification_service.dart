import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Manages Firebase Core initialization, FCM token synchronization, and
/// foreground push notification streams.
///
/// All operations degrade gracefully to no-ops when native Firebase config
/// files (`GoogleService-Info.plist` / `google-services.json`) are absent
/// (for example in unit tests, CI, or unconfigured local builds).
class PushNotificationService {
  PushNotificationService({
    Future<FirebaseApp> Function()? initializeApp,
    FirebaseMessaging Function()? messagingProvider,
  }) : _initializeApp = initializeApp ?? Firebase.initializeApp,
       _messagingProvider =
           messagingProvider ?? (() => FirebaseMessaging.instance);

  final Future<FirebaseApp> Function() _initializeApp;
  final FirebaseMessaging Function() _messagingProvider;

  bool _initialized = false;
  StreamSubscription<String>? _tokenRefreshSubscription;

  /// Whether Firebase Core has been initialized successfully.
  bool get isInitialized => _initialized;

  /// Safely initializes Firebase Core. Returns `true` if Firebase is ready,
  /// or `false` if initialization failed (without throwing).
  Future<bool> initialize() async {
    if (_initialized) return true;
    try {
      await _initializeApp();
      _initialized = true;
      return true;
    } catch (error) {
      debugPrint(
        'PushNotificationService: Firebase unavailable, running in no-op mode ($error)',
      );
      _initialized = false;
      return false;
    }
  }

  /// Requests notification permissions, reads the current FCM token, passes it
  /// to [onToken], and subscribes to token refresh events.
  ///
  /// Safe no-op if Firebase is not initialized.
  Future<void> syncTokenWithBackend(
    Future<void> Function(String token) onToken,
  ) async {
    if (!_initialized) return;

    try {
      final messaging = _messagingProvider();
      await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await onToken(token);
      }

      await _tokenRefreshSubscription?.cancel();
      _tokenRefreshSubscription = messaging.onTokenRefresh.listen((newToken) {
        if (newToken.isNotEmpty) {
          unawaited(
            onToken(newToken).catchError((Object error) {
              debugPrint(
                'PushNotificationService: failed to sync refreshed token ($error)',
              );
            }),
          );
        }
      });
    } catch (error) {
      debugPrint(
        'PushNotificationService: failed to sync FCM token ($error)',
      );
    }
  }

  /// Stream of incoming FCM messages while the app is in the foreground.
  /// Returns an empty stream when Firebase is not initialized.
  Stream<RemoteMessage> get foregroundMessages {
    if (!_initialized) {
      return const Stream<RemoteMessage>.empty();
    }
    return FirebaseMessaging.onMessage;
  }

  /// Releases the token refresh subscription.
  Future<void> dispose() async {
    await _tokenRefreshSubscription?.cancel();
    _tokenRefreshSubscription = null;
  }
}

final pushNotificationServiceProvider = Provider<PushNotificationService>((
  ref,
) {
  final service = PushNotificationService();
  ref.onDispose(service.dispose);
  return service;
});
