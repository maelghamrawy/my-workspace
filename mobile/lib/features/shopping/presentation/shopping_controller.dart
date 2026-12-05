import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/app_exception.dart';
import '../../../core/network/network_providers.dart';
import '../../../core/realtime/realtime_providers.dart';
import '../../../core/storage/storage_providers.dart';
import '../../../core/supabase/supabase_provider.dart';
import '../../../core/ws/ws_event.dart';
import '../../../core/ws/ws_providers.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../data/shopping_repository_impl.dart';
import '../data/supabase_shopping_repository.dart';
import '../domain/billing_cycle.dart';
import '../domain/shop_order.dart';
import '../domain/shopping_repository.dart';
import '../domain/workspace.dart';
import 'shopping_state.dart';

final shoppingRepositoryProvider = Provider<ShoppingRepository>(
  (ref) {
    final supabaseClient = ref.watch(supabaseClientProvider);
    if (supabaseClient != null) {
      return SupabaseShoppingRepository(client: supabaseClient);
    }
    return ShoppingRepositoryImpl(dio: ref.watch(dioProvider));
  },
);

class ShoppingController extends Notifier<ShoppingState> {
  ShoppingRepository get _repo => ref.read(shoppingRepositoryProvider);

  @override
  ShoppingState build() {
    final realtimeService = ref.watch(supabaseRealtimeServiceProvider);
    final wsClient = realtimeService == null ? ref.watch(wsClientProvider) : null;

    final eventStream = realtimeService?.events ?? wsClient?.events;
    if (eventStream != null) {
      final subscription = eventStream.listen((event) {
        if (!ref.mounted) return;
        state = state.applyEvent(event);
        _refreshAfter(event);
      });
      ref.onDispose(subscription.cancel);
    }

    ref.listen(authControllerProvider, (previous, next) {
      if (previous?.isAuthenticated == true && !next.isAuthenticated) {
        state = const ShoppingState();
        realtimeService?.disconnect();
        wsClient?.disconnect();
      }
    });
    return const ShoppingState();
  }

  Future<void> ensureHome() async {
    if (state.homeLoading || state.homeLoaded) return;
    state = state.copyWith(homeLoading: true, clearHomeError: true);
    try {
      final items = await _repo.listHome();
      if (!ref.mounted) return;
      state = state.copyWith(
        home: items,
        homeLoading: false,
        homeLoaded: true,
      );
      await _syncSockets(items.map((workspace) => workspace.id));
    } on AppException catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(homeLoading: false, homeError: error);
    }
  }

  Future<void> reloadHome() async {
    state = state.copyWith(homeLoaded: false);
    await ensureHome();
  }

  Future<void> ensurePending() async {
    if (state.pendingLoading || state.pendingLoaded) return;
    state = state.copyWith(pendingLoading: true, clearPendingError: true);
    try {
      final items = await _repo.listPending();
      if (!ref.mounted) return;
      state = state.copyWith(
        pending: items,
        pendingLoading: false,
        pendingLoaded: true,
      );
    } on AppException catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(pendingLoading: false, pendingError: error);
    }
  }

  Future<void> reloadPending() async {
    state = state.copyWith(pendingLoaded: false);
    await ensurePending();
  }

  Future<void> openDetail(String workspaceId, {String? cycle}) async {
    final existing = state.details[workspaceId];
    final known = existing?.workspace ??
        state.home.where((item) => item.id == workspaceId).firstOrNull;
    if (known != null) {
      state = state.copyWith(details: {
        ...state.details,
        workspaceId: DetailSlice(
          workspace: known,
          cycle: cycle ?? existing?.cycle ?? known.billingCycle,
          orders: existing?.orders ?? const [],
          staples: existing?.staples ?? const [],
          memberNames: existing?.memberNames ?? const {},
          loading: true,
        ),
      });
    }
    try {
      final workspace = await _repo.getWorkspace(workspaceId);
      if (!ref.mounted) return;
      final selected = cycle ??
          state.details[workspaceId]?.cycle ??
          workspace.billingCycle;
      final orders = await _repo.listOrders(
        workspaceId: workspaceId,
        billingCycle: selected,
      );
      final members = await _repo.listMembers(workspaceId);
      final staples = workspace.isRecurring
          ? await _repo.listStaples(workspaceId)
          : const <Staple>[];
      if (!ref.mounted) return;
      _putWorkspace(workspace);
      state = state.copyWith(details: {
        ...state.details,
        workspaceId: DetailSlice(
          workspace: workspace,
          cycle: orders.billingCycle,
          orders: orders.items,
          staples: staples,
          memberNames: {
            for (final member in members) member.userId: member.displayName,
          },
        ),
      });
    } on AppException catch (error) {
      if (!ref.mounted) return;
      final slice = state.details[workspaceId];
      if (slice == null) return;
      state = state.copyWith(details: {
        ...state.details,
        workspaceId: slice.copyWith(loading: false, error: error),
      });
    }
  }

  Future<void> setCycle(String workspaceId, String cycle) async {
    final slice = state.details[workspaceId];
    if (slice == null) return;
    state = state.copyWith(details: {
      ...state.details,
      workspaceId: slice.copyWith(cycle: cycle, loading: true, clearError: true),
    });
    try {
      final orders = await _repo.listOrders(
        workspaceId: workspaceId,
        billingCycle: cycle,
      );
      if (!ref.mounted) return;
      final current = state.details[workspaceId] ?? slice;
      state = state.copyWith(details: {
        ...state.details,
        workspaceId: current.copyWith(
          cycle: orders.billingCycle,
          orders: orders.items,
          loading: false,
        ),
      });
    } on AppException catch (error) {
      if (!ref.mounted) return;
      final current = state.details[workspaceId];
      if (current == null) return;
      state = state.copyWith(details: {
        ...state.details,
        workspaceId: current.copyWith(loading: false, error: error),
      });
    }
  }

  Future<Workspace> createWorkspace(WorkspaceDraft draft) async {
    final created = await _repo.createWorkspace(draft);
    final home = created.isVisibleOnHome()
        ? [created, ...state.home]
        : state.home;
    state = state.copyWith(home: home, homeLoaded: true);
    await _syncSockets(state.home.map((workspace) => workspace.id));
    return created;
  }

  Future<Workspace> joinWorkspace(String inviteCode) async {
    final joined = await _repo.joinWorkspace(inviteCode);
    return _afterJoin(joined);
  }

  Future<Workspace> joinWorkspaceByToken(String inviteToken) async {
    final joined = await _repo.joinWorkspaceByToken(inviteToken);
    return _afterJoin(joined);
  }

  Future<Workspace> rotateInviteToken(String workspaceId) async {
    final updated = await _repo.rotateInviteToken(workspaceId);
    _putWorkspace(updated);
    return updated;
  }

  Future<Workspace> _afterJoin(Workspace joined) async {
    final rest = [for (final item in state.home) if (item.id != joined.id) item];
    final home = joined.isVisibleOnHome() ? [joined, ...rest] : rest;
    state = state.copyWith(home: home, homeLoaded: true);
    await _syncSockets(state.home.map((workspace) => workspace.id));
    return joined;
  }

  Future<void> updateWorkspace({
    required String id,
    String? name,
    String? budgetAmount,
    int? renewalDay,
    String? alertLabel,
    bool setAlertLabel = false,
  }) async {
    final updated = await _repo.updateWorkspace(
      id: id,
      name: name,
      budgetAmount: budgetAmount,
      renewalDay: renewalDay,
      alertLabel: alertLabel,
      setAlertLabel: setAlertLabel,
    );
    _putWorkspace(updated);
  }

  Future<void> deleteWorkspace(String id) async {
    await _repo.deleteWorkspace(id);
    final details = Map<String, DetailSlice>.from(state.details)..remove(id);
    state = state.copyWith(
      home: [for (final item in state.home) if (item.id != id) item],
      details: details,
    );
    final realtimeService = ref.read(supabaseRealtimeServiceProvider);
    if (realtimeService != null) {
      realtimeService.unsubscribeWorkspace(id);
    } else {
      ref.read(wsClientProvider).unsubscribeWorkspace(id);
    }
  }

  Future<ShopOrder> createOrder({
    required String workspaceId,
    required String name,
    required String billingCycle,
  }) async {
    final order = await _repo.createOrder(
      workspaceId: workspaceId,
      name: name,
      billingCycle: billingCycle,
    );
    state = state.applyEvent(
      WsEvent(event: WsEventNames.orderCreated, payload: _orderPayload(order)),
    );
    return order;
  }

  Future<ShopOrder> updateOrder({
    required String workspaceId,
    required String orderId,
    required String name,
  }) async {
    final order = await _repo.updateOrder(
      workspaceId: workspaceId,
      orderId: orderId,
      name: name,
    );
    state = state.applyEvent(
      WsEvent(event: WsEventNames.orderUpdated, payload: _orderPayload(order)),
    );
    return order;
  }

  Future<PurchaseResult> purchase({
    required String workspaceId,
    required String orderId,
    required String quantity,
    required String price,
  }) async {
    final result = await _repo.purchase(
      workspaceId: workspaceId,
      orderId: orderId,
      quantity: quantity,
      price: price,
    );
    state = state.applyPurchase(result);
    return result;
  }

  Future<void> deleteOrder({
    required String workspaceId,
    required String orderId,
  }) async {
    await _repo.deleteOrder(workspaceId: workspaceId, orderId: orderId);
    state = state.applyEvent(
      WsEvent(
        event: WsEventNames.orderDeleted,
        workspaceId: workspaceId,
        payload: {'order_id': orderId},
      ),
    );
  }

  Future<Staple> createStaple({
    required String workspaceId,
    required String name,
    required String defaultQty,
    String? notes,
  }) async {
    final staple = await _repo.createStaple(
      workspaceId: workspaceId,
      name: name,
      defaultQty: defaultQty,
      notes: notes,
    );
    state = state.applyEvent(
      WsEvent(
        event: WsEventNames.stapleCreated,
        workspaceId: workspaceId,
        payload: {
          'id': staple.id,
          'workspace_id': staple.workspaceId,
          'name': staple.name,
          'default_qty': staple.defaultQty,
          'notes': staple.notes,
        },
      ),
    );
    return staple;
  }

  Future<Staple> updateStaple({
    required String workspaceId,
    required String stapleId,
    required String name,
    required String defaultQty,
    String? notes,
  }) async {
    final staple = await _repo.updateStaple(
      workspaceId: workspaceId,
      stapleId: stapleId,
      name: name,
      defaultQty: defaultQty,
      notes: notes,
    );
    state = state.applyEvent(
      WsEvent(
        event: WsEventNames.stapleUpdated,
        workspaceId: workspaceId,
        payload: {
          'id': staple.id,
          'workspace_id': staple.workspaceId,
          'name': staple.name,
          'default_qty': staple.defaultQty,
          'notes': staple.notes,
        },
      ),
    );
    return staple;
  }

  Future<void> deleteStaple({
    required String workspaceId,
    required String stapleId,
  }) async {
    await _repo.deleteStaple(workspaceId: workspaceId, stapleId: stapleId);
    state = state.applyEvent(
      WsEvent(
        event: WsEventNames.stapleDeleted,
        workspaceId: workspaceId,
        payload: {'staple_id': stapleId},
      ),
    );
  }

  Future<void> notifyShopping(String workspaceId) =>
      _repo.notifyShopping(workspaceId);

  void _putWorkspace(Workspace workspace) {
    final home = [
      for (final item in state.home)
        if (item.id == workspace.id) workspace else item,
    ];
    final slice = state.details[workspace.id];
    state = state.copyWith(
      home: home,
      details: slice == null
          ? state.details
          : {
              ...state.details,
              workspace.id: slice.copyWith(workspace: workspace),
            },
    );
  }

  Future<void> _syncSockets(Iterable<String> ids) async {
    final realtimeService = ref.read(supabaseRealtimeServiceProvider);
    if (realtimeService != null) {
      // Use Supabase Realtime
      final next = ids.toSet();
      for (final id in realtimeService.subscribedWorkspaces.difference(next)) {
        realtimeService.unsubscribeWorkspace(id);
      }
      for (final id in next) {
        realtimeService.subscribeWorkspace(id);
      }
    } else {
      // Fall back to WebSocket client
      final client = ref.read(wsClientProvider);
      final tokens = await ref.read(tokenStoreProvider).read();
      if (!ref.mounted) return;
      if (tokens != null && !client.isConnected) {
        try {
          await client.connect(tokens.accessToken);
        } on Object {
          // Live updates resume on the next successful connect.
        }
      }
      if (!ref.mounted) return;
      final next = ids.toSet();
      for (final id in client.subscribedWorkspaces.difference(next)) {
        client.unsubscribeWorkspace(id);
      }
      for (final id in next) {
        client.subscribeWorkspace(id);
      }
    }
  }

  void _refreshAfter(WsEvent event) {
    final id = event.workspaceId;
    if (id == null) return;
    if (!event.isOrderEvent &&
        !event.isStapleEvent &&
        event.event != WsEventNames.workspaceUpdated &&
        event.event != WsEventNames.billingCycleRenewed) {
      return;
    }
    Future<void>(() async {
      if (!ref.mounted) return;
      try {
        final pending = await _repo.listPending();
        if (!ref.mounted) return;
        state = state.copyWith(pending: pending, pendingLoaded: true);
        if (state.details.containsKey(id)) {
          await openDetail(id, cycle: state.details[id]?.cycle);
        }
      } on AppException {
        // The event was already applied locally.
      }
    });
  }

  Map<String, dynamic> _orderPayload(ShopOrder order) => {
        'id': order.id,
        'workspace_id': order.workspaceId,
        'workspace_name': order.workspaceName,
        'name': order.name,
        'status': order.status == OrderStatus.purchased ? 'purchased' : 'pending',
        'billing_cycle': order.billingCycle,
        'quantity': order.quantity,
        'price': order.price,
        'created_by': order.createdBy,
        'purchased_by': order.purchasedBy,
        'staple_id': order.stapleId,
      };
}

final shoppingControllerProvider =
    NotifierProvider<ShoppingController, ShoppingState>(ShoppingController.new);
