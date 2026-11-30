import 'package:equatable/equatable.dart';

import '../../../core/network/app_exception.dart';
import '../../../core/ws/ws_event.dart';
import '../domain/json_values.dart';
import '../domain/shop_order.dart';
import '../domain/workspace.dart';

class DetailSlice extends Equatable {
  const DetailSlice({
    required this.workspace,
    required this.cycle,
    this.orders = const [],
    this.staples = const [],
    this.memberNames = const {},
    this.loading = false,
    this.error,
  });

  final Workspace workspace;
  final String cycle;
  final List<ShopOrder> orders;
  final List<Staple> staples;
  final Map<String, String> memberNames;
  final bool loading;
  final AppException? error;

  List<ShopOrder> get pendingOrders =>
      [for (final order in orders) if (order.isPending) order];

  List<ShopOrder> get purchasedOrders =>
      [for (final order in orders) if (!order.isPending) order];

  DetailSlice copyWith({
    Workspace? workspace,
    String? cycle,
    List<ShopOrder>? orders,
    List<Staple>? staples,
    Map<String, String>? memberNames,
    bool? loading,
    AppException? error,
    bool clearError = false,
  }) {
    return DetailSlice(
      workspace: workspace ?? this.workspace,
      cycle: cycle ?? this.cycle,
      orders: orders ?? this.orders,
      staples: staples ?? this.staples,
      memberNames: memberNames ?? this.memberNames,
      loading: loading ?? this.loading,
      error: clearError ? null : error ?? this.error,
    );
  }

  @override
  List<Object?> get props =>
      [workspace, cycle, orders, staples, memberNames, loading, error];
}

class ShoppingState extends Equatable {
  const ShoppingState({
    this.home = const [],
    this.homeLoading = false,
    this.homeLoaded = false,
    this.homeError,
    this.pending = const [],
    this.pendingLoading = false,
    this.pendingLoaded = false,
    this.pendingError,
    this.details = const {},
  });

  final List<Workspace> home;
  final bool homeLoading;
  final bool homeLoaded;
  final AppException? homeError;
  final List<ShopOrder> pending;
  final bool pendingLoading;
  final bool pendingLoaded;
  final AppException? pendingError;
  final Map<String, DetailSlice> details;

  int get pendingTotal =>
      home.fold<int>(0, (sum, workspace) => sum + workspace.pendingCount);

  ShoppingState copyWith({
    List<Workspace>? home,
    bool? homeLoading,
    bool? homeLoaded,
    AppException? homeError,
    bool clearHomeError = false,
    List<ShopOrder>? pending,
    bool? pendingLoading,
    bool? pendingLoaded,
    AppException? pendingError,
    bool clearPendingError = false,
    Map<String, DetailSlice>? details,
  }) {
    return ShoppingState(
      home: home ?? this.home,
      homeLoading: homeLoading ?? this.homeLoading,
      homeLoaded: homeLoaded ?? this.homeLoaded,
      homeError: clearHomeError ? null : homeError ?? this.homeError,
      pending: pending ?? this.pending,
      pendingLoading: pendingLoading ?? this.pendingLoading,
      pendingLoaded: pendingLoaded ?? this.pendingLoaded,
      pendingError: clearPendingError ? null : pendingError ?? this.pendingError,
      details: details ?? this.details,
    );
  }

  /// Applies a server event immediately so open screens move together.
  ShoppingState applyEvent(WsEvent event) {
    final payload = event.payload;
    switch (event.event) {
      case WsEventNames.orderCreated:
      case WsEventNames.orderUpdated:
        final order = _orderFrom(payload);
        if (order == null) return this;
        return _upsertOrder(order);
      case WsEventNames.orderPurchased:
        final order = _orderFrom(payload);
        if (order == null) return this;
        final purchased = order.copyWith(status: OrderStatus.purchased);
        return _upsertOrder(purchased).applyBudget(
          workspaceId: purchased.workspaceId,
          spent: jsonStringOrNull(payload['spent_amount']),
          remaining: jsonStringOrNull(payload['remaining_budget']),
          cycle: event.billingCycle,
        );
      case WsEventNames.orderDeleted:
        final id = jsonStringOrNull(payload['order_id']);
        if (id == null) return this;
        return _removeOrder(id, event.workspaceId);
      case WsEventNames.stapleCreated:
      case WsEventNames.stapleUpdated:
        final staple = _stapleFrom(payload);
        if (staple == null) return this;
        return _upsertStaple(staple);
      case WsEventNames.stapleDeleted:
        final id = jsonStringOrNull(payload['staple_id']);
        if (id == null) return this;
        return _removeStaple(id, event.workspaceId);
      case WsEventNames.workspaceUpdated:
        final workspace = _workspaceFrom(payload);
        if (workspace == null) return this;
        return _replaceWorkspace(workspace);
      default:
        return this;
    }
  }

  ShoppingState applyPurchase(PurchaseResult result) {
    final purchased = result.order.copyWith(status: OrderStatus.purchased);
    return _upsertOrder(purchased).applyBudget(
      workspaceId: result.workspace.id.isEmpty
          ? purchased.workspaceId
          : result.workspace.id,
      spent: result.workspace.spentAmount,
      remaining: result.workspace.remainingBudget,
      cycle: result.workspace.billingCycle,
    );
  }

  ShoppingState applyBudget({
    required String workspaceId,
    required String? spent,
    required String? remaining,
    String? cycle,
  }) {
    if (spent == null && remaining == null) return this;
    Workspace patch(Workspace workspace) {
      if (workspace.id != workspaceId) return workspace;
      return workspace.copyWith(
        spentAmount: spent,
        remainingBudget: remaining,
        billingCycle: cycle?.isNotEmpty == true ? cycle : null,
      );
    }

    final nextDetails = <String, DetailSlice>{};
    for (final entry in details.entries) {
      final slice = entry.value;
      nextDetails[entry.key] = slice.workspace.id == workspaceId
          ? slice.copyWith(workspace: patch(slice.workspace))
          : slice;
    }
    return copyWith(home: [for (final item in home) patch(item)], details: nextDetails);
  }

  ShoppingState _upsertOrder(ShopOrder order) {
    final wasPending = pending.any((item) => item.id == order.id);
    final pendingNext = order.isPending
        ? _replaceIn(pending, order, (item) => item.id == order.id)
        : [for (final item in pending) if (item.id != order.id) item];
    return copyWith(
      pending: pendingNext,
      home: [
        for (final workspace in home)
          workspace.id == order.workspaceId
              ? workspace.copyWith(
                  pendingCount: _pendingCount(
                    workspace,
                    pendingNext,
                    delta: order.isPending
                        ? (wasPending ? 0 : 1)
                        : (wasPending ? -1 : 0),
                  ),
                )
              : workspace,
      ],
      details: _mapDetails(order.workspaceId, (slice) {
        if (slice.cycle.isNotEmpty && slice.cycle != order.billingCycle) {
          return slice;
        }
        return slice.copyWith(
          orders: _replaceIn(slice.orders, order, (item) => item.id == order.id),
        );
      }),
    );
  }

  ShoppingState _removeOrder(String orderId, String? workspaceId) {
    final pendingNext = [for (final item in pending) if (item.id != orderId) item];
    return copyWith(
      pending: pendingNext,
      home: [
        for (final workspace in home)
          if (workspaceId == null || workspace.id == workspaceId)
            workspace.copyWith(
              pendingCount: _pendingCount(
                workspace,
                pendingNext,
                delta: pending.any(
                  (item) =>
                      item.id == orderId && item.workspaceId == workspace.id,
                )
                    ? -1
                    : 0,
              ),
            )
          else
            workspace,
      ],
      details: _mapDetails(workspaceId, (slice) {
        return slice.copyWith(
          orders: [for (final item in slice.orders) if (item.id != orderId) item],
        );
      }),
    );
  }

  ShoppingState _upsertStaple(Staple staple) {
    return copyWith(
      details: _mapDetails(staple.workspaceId, (slice) {
        return slice.copyWith(
          staples: _replaceIn(
            slice.staples,
            staple,
            (item) => item.id == staple.id,
          ),
        );
      }),
    );
  }

  ShoppingState _removeStaple(String stapleId, String? workspaceId) {
    return copyWith(
      details: _mapDetails(workspaceId, (slice) {
        return slice.copyWith(
          staples: [
            for (final item in slice.staples)
              if (item.id != stapleId) item,
          ],
        );
      }),
    );
  }

  ShoppingState _replaceWorkspace(Workspace workspace) {
    final known = home.where((item) => item.id == workspace.id).firstOrNull;
    final merged = known == null
        ? workspace
        : known.copyWith(
            name: workspace.name,
            budgetAmount: workspace.budgetAmount,
            spentAmount: workspace.spentAmount,
            remainingBudget: workspace.remainingBudget,
            billingCycle: workspace.billingCycle,
            renewalDay: workspace.renewalDay,
            pendingCount: workspace.pendingCount,
          );
    return copyWith(
      home: known == null
          ? home
          : [for (final item in home) item.id == workspace.id ? merged : item],
      details: _mapDetails(workspace.id, (slice) {
        return slice.copyWith(workspace: merged);
      }),
    );
  }

  Map<String, DetailSlice> _mapDetails(
    String? workspaceId,
    DetailSlice Function(DetailSlice slice) transform,
  ) {
    if (workspaceId == null) {
      return {for (final entry in details.entries) entry.key: transform(entry.value)};
    }
    final slice = details[workspaceId];
    if (slice == null) return details;
    return {...details, workspaceId: transform(slice)};
  }

  static ShopOrder? _orderFrom(Map<String, dynamic> payload) {
    final nested = payload['order'];
    final source = nested is Map ? jsonMap(nested) : payload;
    if (source['id'] == null || source['name'] == null) return null;
    return ShopOrder.fromJson(source);
  }

  static Staple? _stapleFrom(Map<String, dynamic> payload) {
    final nested = payload['staple'];
    final source = nested is Map ? jsonMap(nested) : payload;
    if (source['id'] == null || source['name'] == null) return null;
    return Staple.fromJson(source);
  }

  static Workspace? _workspaceFrom(Map<String, dynamic> payload) {
    final nested = payload['workspace'];
    final source = nested is Map ? jsonMap(nested) : payload;
    if (source['id'] == null || source['name'] == null) return null;
    return Workspace.fromJson(source);
  }

  int _pendingCount(Workspace workspace, List<ShopOrder> pendingNext, {required int delta}) {
    if (pendingLoaded) {
      return pendingNext.where((item) => item.workspaceId == workspace.id).length;
    }
    final next = workspace.pendingCount + delta;
    return next < 0 ? 0 : next;
  }

  static List<T> _replaceIn<T>(
    List<T> items,
    T next,
    bool Function(T item) same,
  ) {
    var found = false;
    final updated = [
      for (final item in items)
        if (same(item))
          () {
            found = true;
            return next;
          }()
        else
          item,
    ];
    if (!found) updated.insert(0, next);
    return updated;
  }

  @override
  List<Object?> get props => [
        home,
        homeLoading,
        homeLoaded,
        homeError,
        pending,
        pendingLoading,
        pendingLoaded,
        pendingError,
        details,
      ];
}
