import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/storage_providers.dart';
import 'dio_client.dart';

/// Counter bumped whenever the API client could not refresh the session.
/// The auth feature listens and signs the user out.
class SessionExpiredNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void fire() => state = state + 1;
}

final sessionExpiredProvider =
    NotifierProvider<SessionExpiredNotifier, int>(SessionExpiredNotifier.new);

final dioProvider = Provider<Dio>((ref) {
  final dio = createDio(
    tokenStore: ref.watch(tokenStoreProvider),
    onSessionExpired: () => ref.read(sessionExpiredProvider.notifier).fire(),
  );
  ref.onDispose(dio.close);
  return dio;
});
