import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_workspace/core/realtime/supabase_realtime_service.dart';
import 'package:my_workspace/core/ws/ws_event.dart';
import 'package:my_workspace/features/shopping/presentation/shopping_state.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../helpers/fake_supabase_query.dart';

void main() {
  setUpAll(() {
    registerFallbackValue(sb.PostgresChangeEvent.all);
    registerFallbackValue(
      const sb.PostgresChangeFilter(
        type: sb.PostgresChangeFilterType.eq,
        column: 'id',
        value: 'test',
      ),
    );
    registerFallbackValue(MockRealtimeChannel());
  });

  late MockSupabaseClient client;
  late MockRealtimeChannel channel;
  late SupabaseRealtimeService service;
  late Map<String, void Function(sb.PostgresChangePayload)> callbacks;

  setUp(() {
    client = MockSupabaseClient();
    channel = MockRealtimeChannel();
    callbacks = {};

    when(() => client.channel(any())).thenReturn(channel);
    when(
      () => channel.onPostgresChanges(
        event: any(named: 'event'),
        schema: any(named: 'schema'),
        table: any(named: 'table'),
        filter: any(named: 'filter'),
        callback: any(named: 'callback'),
      ),
    ).thenAnswer((invocation) {
      final event = invocation.namedArguments[#event] as sb.PostgresChangeEvent;
      final table = invocation.namedArguments[#table] as String;
      final callback = invocation.namedArguments[#callback]
          as void Function(sb.PostgresChangePayload);
      callbacks['$event|$table'] = callback;
      return channel;
    });
    when(() => channel.subscribe()).thenReturn(channel);
    when(() => client.removeChannel(any())).thenAnswer((_) async => 'ok');
    service = SupabaseRealtimeService(client: client);
  });

  tearDown(() async {
    await service.dispose();
  });

  sb.PostgresChangePayload payload({
    required sb.PostgresChangeEvent eventType,
    required String table,
    Map<String, dynamic> oldRecord = const {},
    Map<String, dynamic> newRecord = const {},
  }) {
    return sb.PostgresChangePayload(
      schema: 'public',
      table: table,
      commitTimestamp: DateTime.utc(2026, 12, 4, 12),
      eventType: eventType,
      newRecord: newRecord,
      oldRecord: oldRecord,
      errors: null,
    );
  }

  test('subscribeWorkspace registers postgres_changes for all tables', () {
    service.subscribeWorkspace('ws-123');
    verify(() => client.channel('workspace:ws-123')).called(1);
    verify(() => channel.subscribe()).called(1);
    expect(service.subscribedWorkspaces, contains('ws-123'));
    expect(service.isConnected, isTrue);
    expect(callbacks.keys, containsAll([
      '${sb.PostgresChangeEvent.update}|workspaces',
      '${sb.PostgresChangeEvent.insert}|orders',
      '${sb.PostgresChangeEvent.update}|orders',
      '${sb.PostgresChangeEvent.delete}|orders',
      '${sb.PostgresChangeEvent.insert}|staples',
      '${sb.PostgresChangeEvent.update}|staples',
      '${sb.PostgresChangeEvent.delete}|staples',
    ]));
  });

  test('maps order insert/update/delete to WsEvents and ShoppingState',
      () async {
    final events = <WsEvent>[];
    final sub = service.events.listen(events.add);
    service.subscribeWorkspace('ws-123');

    callbacks['${sb.PostgresChangeEvent.insert}|orders']!(
      payload(
        eventType: sb.PostgresChangeEvent.insert,
        table: 'orders',
        newRecord: {
          'id': 'order-1',
          'workspace_id': 'ws-123',
          'name': 'Milk',
          'status': 'pending',
          'billing_cycle': '2026-12',
          'created_by': 'user-1',
        },
      ),
    );

    callbacks['${sb.PostgresChangeEvent.update}|orders']!(
      payload(
        eventType: sb.PostgresChangeEvent.update,
        table: 'orders',
        oldRecord: {'status': 'pending'},
        newRecord: {
          'id': 'order-1',
          'workspace_id': 'ws-123',
          'name': 'Milk',
          'status': 'purchased',
          'billing_cycle': '2026-12',
          'quantity': 1,
          'unit_price': 12.5,
          'purchased_by': 'user-1',
        },
      ),
    );

    callbacks['${sb.PostgresChangeEvent.delete}|orders']!(
      payload(
        eventType: sb.PostgresChangeEvent.delete,
        table: 'orders',
        oldRecord: {
          'id': 'order-2',
          'workspace_id': 'ws-123',
          'billing_cycle': '2026-12',
        },
      ),
    );

    await Future<void>.delayed(Duration.zero);
    expect(events.map((e) => e.event), [
      WsEventNames.orderCreated,
      WsEventNames.orderPurchased,
      WsEventNames.orderDeleted,
    ]);

    var state = const ShoppingState(pendingLoaded: true);
    for (final event in events) {
      state = state.applyEvent(event);
    }
    expect(state.pending, isEmpty);

    await sub.cancel();
  });

  test('maps staple and workspace changes including billing renewal', () async {
    final events = <WsEvent>[];
    final sub = service.events.listen(events.add);
    service.subscribeWorkspace('ws-123');

    callbacks['${sb.PostgresChangeEvent.insert}|staples']!(
      payload(
        eventType: sb.PostgresChangeEvent.insert,
        table: 'staples',
        newRecord: {
          'id': 'staple-1',
          'workspace_id': 'ws-123',
          'name': 'Sugar',
          'default_qty': 1,
        },
      ),
    );

    callbacks['${sb.PostgresChangeEvent.update}|workspaces']!(
      payload(
        eventType: sb.PostgresChangeEvent.update,
        table: 'workspaces',
        oldRecord: {'active_month': '2026-11'},
        newRecord: {
          'id': 'ws-123',
          'active_month': '2026-12',
        },
      ),
    );

    callbacks['${sb.PostgresChangeEvent.update}|workspaces']!(
      payload(
        eventType: sb.PostgresChangeEvent.update,
        table: 'workspaces',
        newRecord: {
          'id': 'ws-123',
          'name': 'Renamed',
        },
      ),
    );

    await Future<void>.delayed(Duration.zero);
    expect(events.map((e) => e.event), [
      WsEventNames.stapleCreated,
      WsEventNames.billingCycleRenewed,
      WsEventNames.workspaceUpdated,
    ]);
    expect(events[1].billingCycle, '2026-12');
    await sub.cancel();
  });

  test('unsubscribe and disconnect remove channels', () async {
    service.subscribeWorkspace('ws-1');
    service.subscribeWorkspace('ws-2');
    service.unsubscribeWorkspace('ws-1');
    expect(service.subscribedWorkspaces, ['ws-2']);
    await service.disconnect();
    expect(service.subscribedWorkspaces, isEmpty);
    verify(() => client.removeChannel(any())).called(2);
  });
}
