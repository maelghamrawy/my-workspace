import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ws_client.dart';

/// Shared WebSocket client. Connect it after sign-in with the access token.
final wsClientProvider = Provider<WsClient>((ref) {
  final client = WsClient();
  ref.onDispose(client.dispose);
  return client;
});
