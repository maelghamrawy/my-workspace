import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../network/api_config.dart';
import 'ws_event.dart';

typedef WsConnector = WebSocketChannel Function(Uri uri);

/// WebSocket client for `/v1/ws`.
///
/// Connect with a JWT, join workspace rooms, and listen to parsed [events].
class WsClient {
  WsClient({
    String baseUrl = ApiConfig.wsUrl,
    WsConnector? connector,
  })  : _baseUrl = baseUrl,
        _connector = connector ?? WebSocketChannel.connect;

  final String _baseUrl;
  final WsConnector _connector;
  final StreamController<WsEvent> _events = StreamController<WsEvent>.broadcast();
  final Set<String> _subscribed = {};

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;

  /// `ws://host/v1/ws?access_token=<jwt>`.
  static Uri buildUri(String baseUrl, String accessToken) {
    final base = Uri.parse(baseUrl);
    return base.replace(
      queryParameters: {...base.queryParameters, 'access_token': accessToken},
    );
  }

  Stream<WsEvent> get events => _events.stream;

  bool get isConnected => _channel != null;

  Set<String> get subscribedWorkspaces => Set.unmodifiable(_subscribed);

  Future<void> connect(String accessToken) async {
    await disconnect();
    final channel = _connector(buildUri(_baseUrl, accessToken));
    _channel = channel;
    _subscription = channel.stream.listen(
      (raw) {
        final event = WsEvent.tryParse(raw);
        if (event != null) _events.add(event);
      },
      onError: (Object error, StackTrace stack) => _events.addError(error, stack),
      onDone: _onDone,
    );
    // Re-join rooms after a reconnect.
    for (final id in _subscribed) {
      _send({'event': WsActions.subscribeWorkspace, 'workspace_id': id});
    }
  }

  void subscribeWorkspace(String workspaceId) {
    _subscribed.add(workspaceId);
    _send({'event': WsActions.subscribeWorkspace, 'workspace_id': workspaceId});
  }

  void unsubscribeWorkspace(String workspaceId) {
    _subscribed.remove(workspaceId);
    _send({
      'event': WsActions.unsubscribeWorkspace,
      'workspace_id': workspaceId,
    });
  }

  void ping() => _send({'event': WsActions.ping});

  Future<void> disconnect() async {
    await _subscription?.cancel();
    _subscription = null;
    final channel = _channel;
    _channel = null;
    await channel?.sink.close();
  }

  Future<void> dispose() async {
    await disconnect();
    await _events.close();
  }

  void _onDone() {
    _subscription = null;
    _channel = null;
  }

  void _send(Map<String, dynamic> message) {
    _channel?.sink.add(jsonEncode(message));
  }
}
