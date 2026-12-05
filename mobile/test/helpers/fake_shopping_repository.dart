import 'package:my_workspace/features/shopping/domain/billing_cycle.dart';
import 'package:my_workspace/features/shopping/domain/shop_order.dart';
import 'package:my_workspace/features/shopping/domain/shopping_repository.dart';
import 'package:my_workspace/features/shopping/domain/workspace.dart';

/// In-memory shopping API. Widget tests start from an empty catalog.
class FakeShoppingRepository implements ShoppingRepository {
  FakeShoppingRepository({
    List<Workspace> home = const [],
    List<ShopOrder> pending = const [],
  })  : home = [...home],
        pending = [...pending];

  List<Workspace> home;
  List<ShopOrder> pending;
  final List<String> notified = [];
  int deletedOrders = 0;

  @override
  Future<List<Workspace>> listHome() async => home;

  @override
  Future<Workspace> createWorkspace(WorkspaceDraft draft) async {
    final created = Workspace(
      id: 'created',
      name: draft.name.trim(),
      kind: draft.type,
      renewalDay: draft.renewalDay,
      activeMonth: draft.activeMonth,
      alertLabel: draft.normalizedAlertLabel,
      budgetAmount: draft.budgetAmount.trim().isEmpty ? '0.00' : draft.budgetAmount.trim(),
      spentAmount: '0.00',
      remainingBudget:
          draft.budgetAmount.trim().isEmpty ? '0.00' : draft.budgetAmount.trim(),
      inviteCode: 'NEWCODE',
      inviteToken: 'a' * 64,
      billingCycle: draft.activeMonth ?? '2026-11',
    );
    home = [created, ...home];
    return created;
  }

  @override
  Future<Workspace> joinWorkspace(String inviteCode) async {
    final joined = Workspace(
      id: 'joined',
      name: 'Joined $inviteCode',
      kind: WorkspaceKind.recurring,
      renewalDay: 1,
      budgetAmount: '100.00',
      spentAmount: '0.00',
      remainingBudget: '100.00',
      inviteCode: inviteCode.trim(),
      billingCycle: '2026-11',
    );
    home = [joined, ...home];
    return joined;
  }

  @override
  Future<Workspace> joinWorkspaceByToken(String inviteToken) async {
    final joined = Workspace(
      id: 'joined-token',
      name: 'Joined by token',
      kind: WorkspaceKind.recurring,
      renewalDay: 1,
      budgetAmount: '100.00',
      spentAmount: '0.00',
      remainingBudget: '100.00',
      inviteCode: 'TOKCODE1',
      inviteToken: inviteToken.trim().toLowerCase(),
      billingCycle: '2026-11',
    );
    home = [joined, ...home];
    return joined;
  }

  @override
  Future<Workspace> rotateInviteToken(String workspaceId) async {
    final current = await getWorkspace(workspaceId);
    final rotated = current.copyWith(inviteToken: 'b' * 64);
    home = [
      for (final item in home)
        if (item.id == workspaceId) rotated else item,
    ];
    return rotated;
  }

  @override
  Future<Workspace> getWorkspace(String id) async {
    return home.firstWhere((workspace) => workspace.id == id);
  }

  @override
  Future<Workspace> updateWorkspace({
    required String id,
    String? name,
    String? budgetAmount,
    int? renewalDay,
    String? alertLabel,
    bool setAlertLabel = false,
  }) async {
    final current = await getWorkspace(id);
    final updated = current.copyWith(
      name: name,
      budgetAmount: budgetAmount,
      renewalDay: renewalDay,
      remainingBudget: budgetAmount,
      alertLabel: setAlertLabel ? alertLabel : null,
      clearAlertLabel: setAlertLabel && alertLabel == null,
    );
    home = [for (final item in home) if (item.id == id) updated else item];
    return updated;
  }

  @override
  Future<void> deleteWorkspace(String id) async {
    home = [for (final item in home) if (item.id != id) item];
  }

  @override
  Future<List<WorkspaceMember>> listMembers(String workspaceId) async =>
      const [
        WorkspaceMember(userId: 'user-1', displayName: 'Sam'),
      ];

  @override
  Future<List<Staple>> listStaples(String workspaceId) async => const [
        Staple(id: 'staple-1', workspaceId: 'ws-1', name: 'Milk', defaultQty: '1.000'),
      ];

  @override
  Future<Staple> createStaple({
    required String workspaceId,
    required String name,
    required String defaultQty,
    String? notes,
  }) async {
    return Staple(
      id: 'staple-new',
      workspaceId: workspaceId,
      name: name,
      defaultQty: defaultQty,
      notes: notes,
    );
  }

  @override
  Future<Staple> updateStaple({
    required String workspaceId,
    required String stapleId,
    required String name,
    required String defaultQty,
    String? notes,
  }) async {
    return Staple(
      id: stapleId,
      workspaceId: workspaceId,
      name: name,
      defaultQty: defaultQty,
      notes: notes,
    );
  }

  @override
  Future<void> deleteStaple({
    required String workspaceId,
    required String stapleId,
  }) async {}

  @override
  Future<({String billingCycle, List<ShopOrder> items})> listOrders({
    required String workspaceId,
    required String billingCycle,
  }) async {
    return (
      billingCycle: billingCycle,
      items: [
        for (final order in pending)
          if (order.workspaceId == workspaceId &&
              order.billingCycle == billingCycle)
            order,
      ],
    );
  }

  @override
  Future<List<ShopOrder>> listPending() async => pending;

  @override
  Future<ShopOrder> createOrder({
    required String workspaceId,
    required String name,
    required String billingCycle,
  }) async {
    final order = ShopOrder(
      id: 'order-new',
      workspaceId: workspaceId,
      name: name,
      status: OrderStatus.pending,
      billingCycle: billingCycle,
    );
    pending = [order, ...pending];
    return order;
  }

  @override
  Future<ShopOrder> updateOrder({
    required String workspaceId,
    required String orderId,
    required String name,
  }) async {
    final current = pending.firstWhere((order) => order.id == orderId);
    final updated = current.copyWith(name: name);
    pending = [for (final order in pending) if (order.id == orderId) updated else order];
    return updated;
  }

  @override
  Future<PurchaseResult> purchase({
    required String workspaceId,
    required String orderId,
    required String quantity,
    required String price,
  }) async {
    final current = pending.firstWhere((order) => order.id == orderId);
    final purchased = current.copyWith(
      status: OrderStatus.purchased,
      quantity: quantity,
      price: price,
      purchasedBy: 'user-1',
    );
    pending = [for (final order in pending) if (order.id != orderId) order];
    return PurchaseResult(
      order: purchased,
      workspace: WorkspaceBudget(
        id: workspaceId,
        spentAmount: price,
        remainingBudget: '367.50',
        billingCycle: current.billingCycle,
      ),
    );
  }

  @override
  Future<void> deleteOrder({
    required String workspaceId,
    required String orderId,
  }) async {
    deletedOrders += 1;
    pending = [for (final order in pending) if (order.id != orderId) order];
  }

  @override
  Future<void> notifyShopping(String workspaceId) async {
    notified.add(workspaceId);
  }
}
