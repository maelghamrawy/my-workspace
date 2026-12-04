import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../ws/ws_event.dart';

/// Supabase Realtime service subscribing to `postgres_changes` on
/// workspaces, orders, and staples, emitting [WsEvent] for state updates.
class SupabaseRealtimeService {
  SupabaseRealtimeService({required sb.SupabaseClient client})
      : _client = client;

  final sb.SupabaseClient _client;
  final StreamController<WsEvent> _events =
      StreamController<WsEvent>.broadcast();
  final Map<String, sb.RealtimeChannel> _channels = {};
  final Set<String> _subscribed = {};

  Stream<WsEvent> get events => _events.stream;

  Set<String> get subscribedWorkspaces => Set.unmodifiable(_subscribed);

  bool get isConnected => _channels.isNotEmpty;

  void subscribeWorkspace(String workspaceId) {
    if (_subscribed.contains(workspaceId)) return;
    _subscribed.add(workspaceId);

    final channel = _client.channel('workspace:$workspaceId');

    channel
        .onPostgresChanges(
          event: sb.PostgresChangeEvent.update,
          schema: 'public',
          table: 'workspaces',
          filter: sb.PostgresChangeFilter(
            type: sb.PostgresChangeFilterType.eq,
            column: 'id',
            value: workspaceId,
          ),
          callback: (payload) => _onWorkspaceUpdate(workspaceId, payload),
        )
        .onPostgresChanges(
          event: sb.PostgresChangeEvent.insert,
          schema: 'public',
          table: 'orders',
          filter: sb.PostgresChangeFilter(
            type: sb.PostgresChangeFilterType.eq,
            column: 'workspace_id',
            value: workspaceId,
          ),
          callback: (payload) => _onOrderInsert(workspaceId, payload),
        )
        .onPostgresChanges(
          event: sb.PostgresChangeEvent.update,
          schema: 'public',
          table: 'orders',
          filter: sb.PostgresChangeFilter(
            type: sb.PostgresChangeFilterType.eq,
            column: 'workspace_id',
            value: workspaceId,
          ),
          callback: (payload) => _onOrderUpdate(workspaceId, payload),
        )
        .onPostgresChanges(
          event: sb.PostgresChangeEvent.delete,
          schema: 'public',
          table: 'orders',
          filter: sb.PostgresChangeFilter(
            type: sb.PostgresChangeFilterType.eq,
            column: 'workspace_id',
            value: workspaceId,
          ),
          callback: (payload) => _onOrderDelete(workspaceId, payload),
        )
        .onPostgresChanges(
          event: sb.PostgresChangeEvent.insert,
          schema: 'public',
          table: 'staples',
          filter: sb.PostgresChangeFilter(
            type: sb.PostgresChangeFilterType.eq,
            column: 'workspace_id',
            value: workspaceId,
          ),
          callback: (payload) => _onStapleInsert(workspaceId, payload),
        )
        .onPostgresChanges(
          event: sb.PostgresChangeEvent.update,
          schema: 'public',
          table: 'staples',
          filter: sb.PostgresChangeFilter(
            type: sb.PostgresChangeFilterType.eq,
            column: 'workspace_id',
            value: workspaceId,
          ),
          callback: (payload) => _onStapleUpdate(workspaceId, payload),
        )
        .onPostgresChanges(
          event: sb.PostgresChangeEvent.delete,
          schema: 'public',
          table: 'staples',
          filter: sb.PostgresChangeFilter(
            type: sb.PostgresChangeFilterType.eq,
            column: 'workspace_id',
            value: workspaceId,
          ),
          callback: (payload) => _onStapleDelete(workspaceId, payload),
        )
        .subscribe();

    _channels[workspaceId] = channel;
  }

  void unsubscribeWorkspace(String workspaceId) {
    if (!_subscribed.contains(workspaceId)) return;
    _subscribed.remove(workspaceId);

    final channel = _channels.remove(workspaceId);
    _client.removeChannel(channel!);
  }

  Future<void> disconnect() async {
    for (final channel in _channels.values) {
      await _client.removeChannel(channel);
    }
    _channels.clear();
    _subscribed.clear();
  }

  Future<void> dispose() async {
    await disconnect();
    await _events.close();
  }

  void _onWorkspaceUpdate(
    String workspaceId,
    sb.PostgresChangePayload payload,
  ) {
    final newRecord = payload.newRecord;
    if (newRecord.isEmpty) return;

    final oldCycle = payload.oldRecord['active_month'] as String?;
    final newCycle = newRecord['active_month'] as String?;

    if (oldCycle != null && newCycle != null && oldCycle != newCycle) {
      _events.add(WsEvent(
        event: WsEventNames.billingCycleRenewed,
        workspaceId: workspaceId,
        billingCycle: newCycle,
        payload: {
          'id': workspaceId,
          'old_cycle': oldCycle,
          'new_cycle': newCycle,
        },
      ));
    } else {
      _events.add(WsEvent(
        event: WsEventNames.workspaceUpdated,
        workspaceId: workspaceId,
        payload: {'id': workspaceId},
      ));
    }
  }

  void _onOrderInsert(
    String workspaceId,
    sb.PostgresChangePayload payload,
  ) {
    final record = payload.newRecord;
    if (record.isEmpty) return;

    _events.add(WsEvent(
      event: WsEventNames.orderCreated,
      workspaceId: workspaceId,
      billingCycle: record['billing_cycle'] as String?,
      payload: _orderPayload(record),
    ));
  }

  void _onOrderUpdate(
    String workspaceId,
    sb.PostgresChangePayload payload,
  ) {
    final record = payload.newRecord;
    if (record.isEmpty) return;

    final status = record['status'] as String?;
    final event = status == 'purchased'
        ? WsEventNames.orderPurchased
        : WsEventNames.orderUpdated;

    _events.add(WsEvent(
      event: event,
      workspaceId: workspaceId,
      billingCycle: record['billing_cycle'] as String?,
      payload: _orderPayload(record),
    ));
  }

  void _onOrderDelete(
    String workspaceId,
    sb.PostgresChangePayload payload,
  ) {
    final record = payload.oldRecord;
    if (record.isEmpty) return;

    _events.add(WsEvent(
      event: WsEventNames.orderDeleted,
      workspaceId: workspaceId,
      billingCycle: record['billing_cycle'] as String?,
      payload: {'order_id': record['id']},
    ));
  }

  void _onStapleInsert(
    String workspaceId,
    sb.PostgresChangePayload payload,
  ) {
    final record = payload.newRecord;
    if (record.isEmpty) return;

    _events.add(WsEvent(
      event: WsEventNames.stapleCreated,
      workspaceId: workspaceId,
      payload: _staplePayload(record),
    ));
  }

  void _onStapleUpdate(
    String workspaceId,
    sb.PostgresChangePayload payload,
  ) {
    final record = payload.newRecord;
    if (record.isEmpty) return;

    _events.add(WsEvent(
      event: WsEventNames.stapleUpdated,
      workspaceId: workspaceId,
      payload: _staplePayload(record),
    ));
  }

  void _onStapleDelete(
    String workspaceId,
    sb.PostgresChangePayload payload,
  ) {
    final record = payload.oldRecord;
    if (record.isEmpty) return;

    _events.add(WsEvent(
      event: WsEventNames.stapleDeleted,
      workspaceId: workspaceId,
      payload: {'staple_id': record['id']},
    ));
  }

  Map<String, dynamic> _orderPayload(Map<String, dynamic> record) => {
        'id': record['id'],
        'workspace_id': record['workspace_id'],
        'name': record['name'],
        'status': record['status'],
        'billing_cycle': record['billing_cycle'],
        'quantity': record['quantity']?.toString(),
        'price': record['unit_price']?.toString(),
        'staple_id': record['staple_id'],
        'created_by': record['created_by'],
        'purchased_by': record['purchased_by'],
      };

  Map<String, dynamic> _staplePayload(Map<String, dynamic> record) => {
        'id': record['id'],
        'workspace_id': record['workspace_id'],
        'name': record['name'],
        'default_qty': record['default_qty']?.toString(),
        'notes': record['notes'],
      };
}
