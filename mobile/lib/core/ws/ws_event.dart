import 'dart:convert';

import 'package:equatable/equatable.dart';

/// Server → client event names from the API contract.
abstract final class WsEventNames {
  static const orderCreated = 'order.created';
  static const orderUpdated = 'order.updated';
  static const orderPurchased = 'order.purchased';
  static const orderDeleted = 'order.deleted';
  static const stapleCreated = 'staple.created';
  static const stapleUpdated = 'staple.updated';
  static const stapleDeleted = 'staple.deleted';
  static const workspaceUpdated = 'workspace.updated';
  static const billingCycleRenewed = 'billing_cycle.renewed';
  static const pong = 'pong';
}

/// Client → server actions.
abstract final class WsActions {
  static const subscribeWorkspace = 'subscribe.workspace';
  static const unsubscribeWorkspace = 'unsubscribe.workspace';
  static const ping = 'ping';
}

/// Envelope `{ event, workspace_id, billing_cycle, occurred_at, payload }`.
class WsEvent extends Equatable {
  const WsEvent({
    required this.event,
    this.workspaceId,
    this.billingCycle,
    this.occurredAt,
    this.payload = const {},
  });

  /// Parses a raw text frame. Returns `null` for malformed frames.
  static WsEvent? tryParse(Object? raw) {
    try {
      final text = raw is String ? raw : utf8.decode(raw as List<int>);
      final decoded = jsonDecode(text);
      if (decoded is! Map || decoded['event'] is! String) return null;
      final json = Map<String, dynamic>.from(decoded);
      final payload = json['payload'];
      final occurred = json['occurred_at'];
      return WsEvent(
        event: json['event'] as String,
        workspaceId: json['workspace_id'] as String?,
        billingCycle: json['billing_cycle'] as String?,
        occurredAt: occurred is String ? DateTime.tryParse(occurred) : null,
        payload: payload is Map
            ? Map<String, dynamic>.from(payload)
            : const <String, dynamic>{},
      );
    } catch (_) {
      return null;
    }
  }

  final String event;
  final String? workspaceId;
  final String? billingCycle;
  final DateTime? occurredAt;
  final Map<String, dynamic> payload;

  bool get isOrderEvent => event.startsWith('order.');
  bool get isStapleEvent => event.startsWith('staple.');

  @override
  List<Object?> get props =>
      [event, workspaceId, billingCycle, occurredAt, payload];
}
