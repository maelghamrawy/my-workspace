import 'package:equatable/equatable.dart';

import 'json_values.dart';

enum OrderStatus { pending, purchased }

class ShopOrder extends Equatable {
  const ShopOrder({
    required this.id,
    required this.workspaceId,
    required this.name,
    required this.status,
    required this.billingCycle,
    this.workspaceName = '',
    this.stapleId,
    this.quantity,
    this.price,
    this.createdBy = '',
    this.purchasedBy,
    this.purchasedAt,
    this.createdAt,
  });

  factory ShopOrder.fromJson(Map<String, dynamic> json) {
    final status = json['status'] == 'purchased'
        ? OrderStatus.purchased
        : OrderStatus.pending;
    return ShopOrder(
      id: jsonString(json['id']),
      workspaceId: jsonString(json['workspace_id']),
      workspaceName: jsonString(json['workspace_name']),
      stapleId: jsonStringOrNull(json['staple_id']),
      name: jsonString(json['name']),
      status: status,
      billingCycle: jsonString(json['billing_cycle']),
      quantity: jsonStringOrNull(json['quantity']),
      price: jsonStringOrNull(json['price']),
      createdBy: jsonString(json['created_by']),
      purchasedBy: jsonStringOrNull(json['purchased_by']),
      purchasedAt: jsonDate(json['purchased_at']),
      createdAt: jsonDate(json['created_at']),
    );
  }

  final String id;
  final String workspaceId;
  final String workspaceName;
  final String? stapleId;
  final String name;
  final OrderStatus status;
  final String billingCycle;
  final String? quantity;
  final String? price;
  final String createdBy;
  final String? purchasedBy;
  final DateTime? purchasedAt;
  final DateTime? createdAt;

  bool get isPending => status == OrderStatus.pending;

  ShopOrder copyWith({
    String? name,
    OrderStatus? status,
    String? quantity,
    String? price,
    String? purchasedBy,
    DateTime? purchasedAt,
    String? workspaceName,
  }) {
    return ShopOrder(
      id: id,
      workspaceId: workspaceId,
      workspaceName: workspaceName ?? this.workspaceName,
      stapleId: stapleId,
      name: name ?? this.name,
      status: status ?? this.status,
      billingCycle: billingCycle,
      quantity: quantity ?? this.quantity,
      price: price ?? this.price,
      createdBy: createdBy,
      purchasedBy: purchasedBy ?? this.purchasedBy,
      purchasedAt: purchasedAt ?? this.purchasedAt,
      createdAt: createdAt,
    );
  }

  @override
  List<Object?> get props => [
        id,
        workspaceId,
        workspaceName,
        stapleId,
        name,
        status,
        billingCycle,
        quantity,
        price,
        createdBy,
        purchasedBy,
        purchasedAt,
        createdAt,
      ];
}

class Staple extends Equatable {
  const Staple({
    required this.id,
    required this.workspaceId,
    required this.name,
    required this.defaultQty,
    this.notes,
    this.createdAt,
  });

  factory Staple.fromJson(Map<String, dynamic> json) {
    return Staple(
      id: jsonString(json['id']),
      workspaceId: jsonString(json['workspace_id']),
      name: jsonString(json['name']),
      defaultQty: jsonString(json['default_qty'], fallback: '1.000'),
      notes: jsonStringOrNull(json['notes']),
      createdAt: jsonDate(json['created_at']),
    );
  }

  final String id;
  final String workspaceId;
  final String name;
  final String defaultQty;
  final String? notes;
  final DateTime? createdAt;

  @override
  List<Object?> get props =>
      [id, workspaceId, name, defaultQty, notes, createdAt];
}

class PurchaseResult extends Equatable {
  const PurchaseResult({required this.order, required this.workspace});

  final ShopOrder order;
  final WorkspaceBudget workspace;

  @override
  List<Object?> get props => [order, workspace];
}

/// Budget slice returned by `POST .../purchase`.
class WorkspaceBudget extends Equatable {
  const WorkspaceBudget({
    required this.id,
    required this.spentAmount,
    required this.remainingBudget,
    required this.billingCycle,
  });

  factory WorkspaceBudget.fromJson(Map<String, dynamic> json) {
    return WorkspaceBudget(
      id: jsonString(json['id']),
      spentAmount: jsonString(json['spent_amount'], fallback: '0.00'),
      remainingBudget: jsonString(json['remaining_budget'], fallback: '0.00'),
      billingCycle: jsonString(json['billing_cycle']),
    );
  }

  final String id;
  final String spentAmount;
  final String remainingBudget;
  final String billingCycle;

  @override
  List<Object?> get props => [id, spentAmount, remainingBudget, billingCycle];
}
