import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_workspace/core/l10n/app_locales.dart';
import 'package:my_workspace/features/home/presentation/home_screen.dart';
import 'package:my_workspace/features/shopping/domain/billing_cycle.dart';
import 'package:my_workspace/features/shopping/domain/shop_order.dart';
import 'package:my_workspace/features/shopping/domain/workspace.dart';
import 'package:my_workspace/features/shopping/presentation/order_sheets.dart';
import 'package:my_workspace/features/workspace_detail/presentation/workspace_detail_screen.dart';

import '../helpers/fake_shopping_repository.dart';
import '../helpers/test_harness.dart';

const _groceries = Workspace(
  id: 'ws-1',
  name: 'Groceries',
  kind: WorkspaceKind.recurring,
  renewalDay: 28,
  alertLabel: "I'm at the supermarket",
  budgetAmount: '4000.00',
  spentAmount: '1550.00',
  remainingBudget: '2450.00',
  inviteCode: 'HOME7K',
  billingCycle: '2026-11',
  pendingCount: 4,
);

const _trip = Workspace(
  id: 'ws-2',
  name: 'Summer trip',
  kind: WorkspaceKind.oneTime,
  activeMonth: '2026-11',
  budgetAmount: '2000.00',
  spentAmount: '800.00',
  remainingBudget: '1200.00',
  inviteCode: 'BEACH1',
  billingCycle: '2026-11',
  pendingCount: 2,
);

const _milk = ShopOrder(
  id: 'order-1',
  workspaceId: 'ws-1',
  workspaceName: 'Groceries',
  name: 'Milk',
  status: OrderStatus.pending,
  billingCycle: '2026-11',
  createdBy: 'user-1',
);

void main() {
  setUpAll(initTestEnvironment);

  testWidgets('home lists budget, pending counts, and no images or avatars',
      (tester) async {
    final shopping = FakeShoppingRepository(home: [_groceries, _trip]);
    await pumpScreen(
      tester,
      const HomeScreen(),
      shopping: shopping,
    );

    expect(find.text('Groceries'), findsOneWidget);
    expect(find.text('Summer trip'), findsOneWidget);
    expect(find.text('Renews on day 28'), findsOneWidget);
    expect(find.text('This month only'), findsOneWidget);
    expect(find.text('4 pending orders'), findsOneWidget);
    expect(find.text('2,450.00 of 4,000.00 left'), findsOneWidget);
    expect(find.byType(CircleAvatar), findsNothing);
    expect(find.byType(Image), findsNothing);
    expect(
      Directionality.of(tester.element(find.byType(HomeScreen))),
      TextDirection.ltr,
    );
  });

  testWidgets('create sheet asks for a renewal day only on recurring spaces',
      (tester) async {
    await pumpScreen(tester, const HomeScreen());

    await tester.tap(find.text('New workspace'));
    await settle(tester);
    expect(find.text('Renews monthly'), findsOneWidget);
    expect(find.text('Automatic renewal day'), findsOneWidget);
    expect(find.text('Alert button text (optional)'), findsOneWidget);
    expect(
      find.text("e.g. I'm at the supermarket · I'm at the airport"),
      findsOneWidget,
    );

    await tester.tap(find.text('This month only'));
    await settle(tester);
    expect(find.text('Automatic renewal day'), findsNothing);
    expect(find.text('Alert button text (optional)'), findsOneWidget);
  });

  testWidgets('one-time workspace without alert hides the notify button',
      (tester) async {
    final shopping = FakeShoppingRepository(home: [_trip]);
    await pumpScreen(
      tester,
      const WorkspaceDetailScreen(workspaceId: 'ws-2'),
      shopping: shopping,
    );

    expect(find.text('Orders for this month only'), findsOneWidget);
    expect(find.textContaining('Staples'), findsNothing);
    expect(find.text("I'm at the supermarket"), findsNothing);
    expect(find.byIcon(Icons.notifications_active_outlined), findsNothing);
  });

  testWidgets('workspace with alert_label shows custom notify button',
      (tester) async {
    final shopping = FakeShoppingRepository(home: [_groceries]);
    await pumpScreen(
      tester,
      const WorkspaceDetailScreen(workspaceId: 'ws-1'),
      shopping: shopping,
    );

    expect(find.text("I'm at the supermarket"), findsOneWidget);
    expect(find.byIcon(Icons.notifications_active_outlined), findsOneWidget);
  });

  testWidgets('purchase sheet rejects a missing price', (tester) async {
    await pumpScreen(
      tester,
      const Scaffold(
        body: PurchaseSheet(order: _milk, workspace: _groceries),
      ),
    );

    await tester.ensureVisible(find.text('Save and confirm'));
    await tester.tap(find.text('Save and confirm'));
    await settle(tester);
    expect(find.text('Enter a price greater than zero.'), findsOneWidget);
  });

  testWidgets('Arabic home is RTL', (tester) async {
    await pumpScreen(
      tester,
      const HomeScreen(),
      locale: AppLocales.arabic,
    );
    expect(
      Directionality.of(tester.element(find.byType(HomeScreen))),
      TextDirection.rtl,
    );
    expect(find.text('مساحة جديدة'), findsOneWidget);
  });

  testWidgets('Arabic create sheet shows optional alert field', (tester) async {
    await pumpScreen(
      tester,
      const HomeScreen(),
      locale: AppLocales.arabic,
    );
    await tester.tap(find.text('مساحة جديدة'));
    await settle(tester);
    expect(find.text('نص زر التنبيه (اختياري)'), findsOneWidget);
    expect(
      find.text('مثال: أنا في السوبرماركت · أنا في المطار'),
      findsOneWidget,
    );
    expect(
      Directionality.of(tester.element(find.byType(HomeScreen))),
      TextDirection.rtl,
    );
  });

  testWidgets('Arabic workspace without alert hides notify button (RTL)',
      (tester) async {
    final shopping = FakeShoppingRepository(home: [_trip]);
    await pumpScreen(
      tester,
      const WorkspaceDetailScreen(workspaceId: 'ws-2'),
      shopping: shopping,
      locale: AppLocales.arabic,
    );

    expect(find.text('طلبات هذا الشهر فقط'), findsOneWidget);
    expect(find.byIcon(Icons.notifications_active_outlined), findsNothing);
    expect(
      Directionality.of(
        tester.element(find.byType(WorkspaceDetailScreen)),
      ),
      TextDirection.rtl,
    );
  });

  testWidgets('Arabic workspace with alert_label shows custom notify button',
      (tester) async {
    const tripWithAlert = Workspace(
      id: 'ws-2',
      name: 'رحلة الصيف',
      kind: WorkspaceKind.oneTime,
      activeMonth: '2026-11',
      alertLabel: 'أنا في المطار',
      budgetAmount: '2000.00',
      spentAmount: '800.00',
      remainingBudget: '1200.00',
      inviteCode: 'BEACH1',
      billingCycle: '2026-11',
      pendingCount: 2,
    );
    final shopping = FakeShoppingRepository(home: [tripWithAlert]);
    await pumpScreen(
      tester,
      const WorkspaceDetailScreen(workspaceId: 'ws-2'),
      shopping: shopping,
      locale: AppLocales.arabic,
    );

    expect(find.text('أنا في المطار'), findsOneWidget);
    expect(find.byIcon(Icons.notifications_active_outlined), findsOneWidget);
    expect(
      Directionality.of(
        tester.element(find.byType(WorkspaceDetailScreen)),
      ),
      TextDirection.rtl,
    );
  });
}
