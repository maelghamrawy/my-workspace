import 'package:flutter_test/flutter_test.dart';
import 'package:my_workspace/core/ws/ws_event.dart';
import 'package:my_workspace/features/shopping/domain/billing_cycle.dart';
import 'package:my_workspace/features/shopping/domain/decimals.dart';
import 'package:my_workspace/features/shopping/domain/shop_order.dart';
import 'package:my_workspace/features/shopping/domain/workspace.dart';
import 'package:my_workspace/features/shopping/presentation/shopping_state.dart';

import '../../helpers/fake_shopping_repository.dart';

void main() {
  test('FakeShoppingRepository updateWorkspace alert_label is partial', () async {
    final repo = FakeShoppingRepository(
      home: [
        const Workspace(
          id: 'ws-1',
          name: 'Home',
          kind: WorkspaceKind.recurring,
          renewalDay: 1,
          alertLabel: 'Keep me',
          budgetAmount: '100.00',
          spentAmount: '0.00',
          remainingBudget: '100.00',
          inviteCode: 'CODE0001',
          billingCycle: '2026-12',
        ),
      ],
    );

    final unchanged = await repo.updateWorkspace(id: 'ws-1', name: 'Home 2');
    expect(unchanged.alertLabel, 'Keep me');

    final set = await repo.updateWorkspace(
      id: 'ws-1',
      alertLabel: 'New alert',
      setAlertLabel: true,
    );
    expect(set.alertLabel, 'New alert');

    final cleared = await repo.updateWorkspace(
      id: 'ws-1',
      alertLabel: null,
      setAlertLabel: true,
    );
    expect(cleared.alertLabel, isNull);
    expect(cleared.hasAlertLabel, isFalse);
  });

  test('renewal day must be 1–31 and one-time needs YYYY-MM', () {
    expect(
      const WorkspaceDraft.recurring(name: 'Home', renewalDay: 0).isValid,
      isFalse,
    );
    expect(
      const WorkspaceDraft.recurring(name: 'Home', renewalDay: 28).isValid,
      isTrue,
    );
    expect(
      const WorkspaceDraft.oneTime(name: 'Trip', activeMonth: '2026-13').isValid,
      isFalse,
    );
    expect(
      const WorkspaceDraft.oneTime(name: 'Trip', activeMonth: '2026-11').isValid,
      isTrue,
    );
    expect(
      WorkspaceDraft.recurring(
        name: 'Home',
        renewalDay: 28,
        alertLabel: 'x' * 61,
      ).isValid,
      isFalse,
    );
    expect(
      const WorkspaceDraft.oneTime(
        name: 'Trip',
        activeMonth: '2026-11',
        alertLabel: "I'm at the airport",
      ).normalizedAlertLabel,
      "I'm at the airport",
    );
  });

  test('purchase amounts reject zero, blank, and extra decimals', () {
    expect(PurchaseAmounts.tryParse('0', '12.50'), isNull);
    expect(PurchaseAmounts.tryParse('1', '0'), isNull);
    expect(PurchaseAmounts.tryParse('1', ''), isNull);
    expect(PurchaseAmounts.tryParse('1.25', '12.5'), isNotNull);
    expect(PurchaseAmounts.tryParse('1.2345', '2'), isNull);
    expect(Decimals.lineTotalCents('2.000', '12.50'), 2500);
  });

  test('decimals.dart overflow caps reject values beyond NUMERIC(12,*)', () {
    // Preserved from Go maxMoney / maxQuantity — used by SupabaseShoppingRepository.
    expect(Decimals.maxMoneyCents, 999999999999);
    expect(Decimals.maxQuantityMilli, 999999999999);
    expect(Decimals.moneyToCents('10000000000'), isNull);
    expect(Decimals.moneyToCents('9999999999.99'), isNotNull);
    expect(Decimals.quantityToMilli('1000000000'), isNull);
    expect(Decimals.quantityToMilli('999999999.999'), isNotNull);
    expect(PurchaseAmounts.tryParse('1', '10000000000'), isNull);
    // Product of legal maxes may exceed the money column; callers (including
    // SupabaseShoppingRepository) must clamp with maxMoneyCents.
    final oversized = Decimals.lineTotalCents('999999999.999', '9999999999.99');
    expect(oversized, isNotNull);
    expect(oversized! > Decimals.maxMoneyCents, isTrue);
  });

  test('ended one_time workspaces are not visible on home (optimistic gating)', () {
    const ended = Workspace(
      id: 'ws-old',
      name: 'Old Party',
      kind: WorkspaceKind.oneTime,
      activeMonth: '2024-01',
      budgetAmount: '20.00',
      spentAmount: '0.00',
      remainingBudget: '20.00',
      inviteCode: 'OLD123',
      billingCycle: '2024-01',
    );
    const current = Workspace(
      id: 'ws-now',
      name: 'Party',
      kind: WorkspaceKind.oneTime,
      activeMonth: '2026-11',
      budgetAmount: '20.00',
      spentAmount: '0.00',
      remainingBudget: '20.00',
      inviteCode: 'NOW123',
      billingCycle: '2026-11',
    );
    final now = DateTime.utc(2026, 11, 15);
    expect(ended.isVisibleOnHome(now), isFalse);
    expect(current.isVisibleOnHome(now), isTrue);
  });

  test('month stepper shifts YYYY-MM across year boundaries', () {
    expect(BillingCycle.shift('2026-12', 1), '2027-01');
    expect(BillingCycle.shift('2026-01', -1), '2025-12');
  });

  test('purchase removes the order from unified pending and updates budget', () {
    const workspace = Workspace(
      id: 'ws-1',
      name: 'Groceries',
      kind: WorkspaceKind.recurring,
      renewalDay: 1,
      budgetAmount: '500.00',
      spentAmount: '120.00',
      remainingBudget: '380.00',
      inviteCode: 'HOME7K',
      billingCycle: '2026-11',
      pendingCount: 1,
    );
    const order = ShopOrder(
      id: 'order-1',
      workspaceId: 'ws-1',
      workspaceName: 'Groceries',
      name: 'Milk',
      status: OrderStatus.pending,
      billingCycle: '2026-11',
      createdBy: 'user-1',
    );
    const start = ShoppingState(
      home: [workspace],
      pending: [order],
      pendingLoaded: true,
      details: {
        'ws-1': DetailSlice(workspace: workspace, cycle: '2026-11', orders: [order]),
      },
    );

    final next = start.applyPurchase(
      const PurchaseResult(
        order: ShopOrder(
          id: 'order-1',
          workspaceId: 'ws-1',
          name: 'Milk',
          status: OrderStatus.purchased,
          billingCycle: '2026-11',
          quantity: '1.000',
          price: '12.50',
          purchasedBy: 'user-1',
        ),
        workspace: WorkspaceBudget(
          id: 'ws-1',
          spentAmount: '132.50',
          remainingBudget: '367.50',
          billingCycle: '2026-11',
        ),
      ),
    );

    expect(next.pending, isEmpty);
    expect(next.home.single.remainingBudget, '367.50');
    expect(next.home.single.pendingCount, 0);
    expect(next.details['ws-1']!.pendingOrders, isEmpty);
    expect(next.details['ws-1']!.purchasedOrders.single.price, '12.50');
  });

  test('order.created from a websocket frame lands in pending', () {
    const start = ShoppingState(pendingLoaded: true);
    final next = start.applyEvent(
      const WsEvent(
        event: WsEventNames.orderCreated,
        workspaceId: 'ws-1',
        billingCycle: '2026-11',
        payload: {
          'id': 'order-9',
          'workspace_id': 'ws-1',
          'workspace_name': 'Groceries',
          'name': 'Bread',
          'status': 'pending',
          'billing_cycle': '2026-11',
        },
      ),
    );
    expect(next.pending.single.name, 'Bread');
  });
}
