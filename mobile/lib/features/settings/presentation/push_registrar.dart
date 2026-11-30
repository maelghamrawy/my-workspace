import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/providers/auth_controller.dart';
import '../domain/push_token_source.dart';

enum PushRegistrationStatus { idle, unavailable, registered, failed }

/// Registers the device token with `PATCH /me` when Firebase can provide one.
class PushRegistrar {
  PushRegistrar({
    required PushTokenSource source,
    required Future<void> Function({String? fcmToken}) patch,
  })  : _source = source,
        _patch = patch;

  final PushTokenSource _source;
  final Future<void> Function({String? fcmToken}) _patch;

  Future<PushRegistrationStatus> register() async {
    final token = (await _source.readToken())?.trim();
    if (token == null || token.isEmpty) {
      return PushRegistrationStatus.unavailable;
    }
    await _patch(fcmToken: token);
    return PushRegistrationStatus.registered;
  }
}

final pushTokenSourceProvider = Provider<PushTokenSource>(
  (ref) => const UnavailablePushTokenSource(),
);

final pushRegistrarProvider = Provider<PushRegistrar>(
  (ref) => PushRegistrar(
    source: ref.watch(pushTokenSourceProvider),
    patch: ({String? fcmToken}) =>
        ref.read(authControllerProvider.notifier).updateProfile(
              fcmToken: fcmToken,
            ),
  ),
);
