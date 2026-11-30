import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_workspace/core/ws/ws_client.dart';
import 'package:my_workspace/core/ws/ws_event.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _FakeSink implements WebSocketSink {
  final List<Object?> sent = [];
  bool closed = false;

  @override
  void add(Object? data) => sent.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<Object?> stream) async {
    await for (final item in stream) {
      sent.add(item);
    }
  }

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    closed = true;
  }

  @override
  Future<void> get done async {}
}

class _FakeChannel extends StreamChannelMixin<Object?>
    implements WebSocketChannel {
  _FakeChannel();

  final StreamController<Object?> incoming = StreamController<Object?>();
  final _FakeSink fakeSink = _FakeSink();

  @override
  Stream<Object?> get stream => incoming.stream;

  @override
  WebSocketSink get sink => fakeSink;

  @override
  Future<void> get ready async {}

  @override
  String? get protocol => null;

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;
}

void main() {
  test('buildUri appends the access token to the ws endpoint', () {
    final uri = WsClient.buildUri('ws://localhost:8080/v1/ws', 'jwt.token');
    expect(uri.toString(), 'ws://localhost:8080/v1/ws?access_token=jwt.token');
    expect(uri.scheme, 'ws');
    expect(uri.path, '/v1/ws');
    expect(uri.queryParameters['access_token'], 'jwt.token');
  });

  test('buildUri encodes unsafe characters', () {
    final uri = WsClient.buildUri('ws://localhost:8080/v1/ws', 'a b&c');
    expect(uri.queryParameters['access_token'], 'a b&c');
  });

  test('connects to the built URL and sends protocol messages', () async {
    final channel = _FakeChannel();
    Uri? connectedTo;
    final client = WsClient(
      baseUrl: 'ws://localhost:8080/v1/ws',
      connector: (uri) {
        connectedTo = uri;
        return channel;
      },
    );

    await client.connect('abc');
    client
      ..subscribeWorkspace('w1')
      ..ping()
      ..unsubscribeWorkspace('w1');

    expect(
      connectedTo.toString(),
      'ws://localhost:8080/v1/ws?access_token=abc',
    );
    final sent = channel.fakeSink.sent
        .map((e) => jsonDecode(e! as String) as Map<String, dynamic>)
        .toList();
    expect(sent, [
      {'event': 'subscribe.workspace', 'workspace_id': 'w1'},
      {'event': 'ping'},
      {'event': 'unsubscribe.workspace', 'workspace_id': 'w1'},
    ]);
    expect(client.subscribedWorkspaces, isEmpty);

    await client.dispose();
    expect(channel.fakeSink.closed, isTrue);
  });

  test('parses server event envelopes and skips malformed frames', () async {
    final channel = _FakeChannel();
    final client = WsClient(connector: (_) => channel);
    final events = <WsEvent>[];
    client.events.listen(events.add);

    await client.connect('abc');
    channel.incoming
      ..add(
        jsonEncode({
          'event': 'order.purchased',
          'workspace_id': 'w1',
          'billing_cycle': '2026-11',
          'occurred_at': '2026-11-29T20:00:00Z',
          'payload': {
            'order': {'id': 'o1'},
            'spent_amount': '132.50',
            'remaining_budget': '367.50',
          },
        }),
      )
      ..add('not json')
      ..add(jsonEncode({'event': 'pong', 'payload': {}}));
    await Future<void>.delayed(Duration.zero);

    expect(events.length, 2);
    final purchased = events.first;
    expect(purchased.event, WsEventNames.orderPurchased);
    expect(purchased.workspaceId, 'w1');
    expect(purchased.billingCycle, '2026-11');
    expect(purchased.occurredAt, DateTime.utc(2026, 11, 29, 20));
    expect(purchased.payload['spent_amount'], '132.50');
    expect(purchased.isOrderEvent, isTrue);
    expect(events.last.event, WsEventNames.pong);

    await client.dispose();
  });

  test('re-subscribes to joined workspaces after reconnect', () async {
    final first = _FakeChannel();
    final second = _FakeChannel();
    final channels = [first, second];
    final client = WsClient(connector: (_) => channels.removeAt(0));

    await client.connect('t1');
    client.subscribeWorkspace('w1');
    await client.connect('t2');

    final replay = second.fakeSink.sent
        .map((e) => jsonDecode(e! as String) as Map<String, dynamic>)
        .toList();
    expect(replay, [
      {'event': 'subscribe.workspace', 'workspace_id': 'w1'},
    ]);

    await client.dispose();
  });
}
