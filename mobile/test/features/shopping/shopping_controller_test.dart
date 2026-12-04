import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_workspace/core/realtime/realtime_providers.dart';
import 'package:my_workspace/core/realtime/supabase_realtime_service.dart';
import 'package:my_workspace/core/supabase/supabase_provider.dart';
import 'package:my_workspace/core/ws/ws_event.dart';
import 'package:my_workspace/features/shopping/data/shopping_repository_impl.dart';
import 'package:my_workspace/features/shopping/data/supabase_shopping_repository.dart';
import 'package:my_workspace/features/shopping/domain/billing_cycle.dart';
import 'package:my_workspace/features/shopping/domain/workspace.dart';
import 'package:my_workspace/features/shopping/presentation/shopping_controller.dart';

import '../../helpers/fake_shopping_repository.dart';
import '../../helpers/fake_supabase_query.dart';

class FakeRealtimeService extends Fake implements SupabaseRealtimeService {
  final _controller = StreamController<WsEvent>.broadcast();
  final Set<String> _subscribed = {};

  @override
  Stream<WsEvent> get events => _controller.stream;

  @override
  Set<String> get subscribedWorkspaces => Set.unmodifiable(_subscribed);

  @override
  bool get isConnected => _subscribed.isNotEmpty;

  @override
  void subscribeWorkspace(String workspaceId) {
    _subscribed.add(workspaceId);
  }

  @override
  void unsubscribeWorkspace(String workspaceId) {
    _subscribed.remove(workspaceId);
  }

  @override
  Future<void> disconnect() async {
    _subscribed.clear();
  }

  @override
  Future<void> dispose() async {
    await disconnect();
    await _controller.close();
  }

  void emit(WsEvent event) => _controller.add(event);
}

void main() {
  test('shoppingRepositoryProvider uses Supabase when client is configured',
      () {
    final client = MockSupabaseClient();
    final container = ProviderContainer(
      overrides: [
        supabaseClientProvider.overrideWithValue(client),
      ],
    );
    addTearDown(container.dispose);

    expect(
      container.read(shoppingRepositoryProvider),
      isA<SupabaseShoppingRepository>(),
    );
  });

  test('shoppingRepositoryProvider falls back to Dio when Supabase is absent',
      () {
    final container = ProviderContainer(
      overrides: [
        supabaseClientProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);

    expect(
      container.read(shoppingRepositoryProvider),
      isA<ShoppingRepositoryImpl>(),
    );
  });

  test('createWorkspace optimistically gates ended one_time off Home', () async {
    final fake = FakeShoppingRepository();
    final realtime = FakeRealtimeService();
    final container = ProviderContainer(
      overrides: [
        shoppingRepositoryProvider.overrideWithValue(fake),
        supabaseRealtimeServiceProvider.overrideWithValue(realtime),
      ],
    );
    addTearDown(() async {
      await realtime.dispose();
      container.dispose();
    });

    final controller = container.read(shoppingControllerProvider.notifier);
    final endedMonth = BillingCycle.shift(
      BillingCycle.fromDate(DateTime.now().toUtc()),
      -2,
    );

    final created = await controller.createWorkspace(
      WorkspaceDraft.oneTime(
        name: 'Past Party',
        activeMonth: endedMonth,
        budgetAmount: '40.00',
      ),
    );

    expect(created.isVisibleOnHome(), isFalse);
    expect(container.read(shoppingControllerProvider).home, isEmpty);
  });

  test('createWorkspace keeps visible workspaces on Home and syncs realtime',
      () async {
    final fake = FakeShoppingRepository();
    final realtime = FakeRealtimeService();
    final container = ProviderContainer(
      overrides: [
        shoppingRepositoryProvider.overrideWithValue(fake),
        supabaseRealtimeServiceProvider.overrideWithValue(realtime),
      ],
    );
    addTearDown(() async {
      await realtime.dispose();
      container.dispose();
    });

    final controller = container.read(shoppingControllerProvider.notifier);
    final created = await controller.createWorkspace(
      const WorkspaceDraft.recurring(
        name: 'Home',
        renewalDay: 1,
        budgetAmount: '100.00',
      ),
    );

    expect(container.read(shoppingControllerProvider).home.single.id, created.id);
    expect(realtime.subscribedWorkspaces, contains(created.id));
  });

  test('realtime order.created updates controller state', () async {
    final fake = FakeShoppingRepository();
    final realtime = FakeRealtimeService();
    final container = ProviderContainer(
      overrides: [
        shoppingRepositoryProvider.overrideWithValue(fake),
        supabaseRealtimeServiceProvider.overrideWithValue(realtime),
      ],
    );
    addTearDown(() async {
      await realtime.dispose();
      container.dispose();
    });

    // Build the notifier so it listens to realtime events.
    container.read(shoppingControllerProvider.notifier);

    realtime.emit(
      const WsEvent(
        event: WsEventNames.orderCreated,
        workspaceId: 'ws-1',
        billingCycle: '2026-12',
        payload: {
          'id': 'order-9',
          'workspace_id': 'ws-1',
          'workspace_name': 'Groceries',
          'name': 'Bread',
          'status': 'pending',
          'billing_cycle': '2026-12',
        },
      ),
    );

    await Future<void>.delayed(Duration.zero);
    final state = container.read(shoppingControllerProvider);
    expect(state.pending.single.name, 'Bread');
  });

  test('deleteWorkspace unsubscribes from SupabaseRealtimeService', () async {
    final fake = FakeShoppingRepository(
      home: [
        const Workspace(
          id: 'ws-1',
          name: 'Home',
          kind: WorkspaceKind.recurring,
          renewalDay: 1,
          budgetAmount: '100.00',
          spentAmount: '0.00',
          remainingBudget: '100.00',
          inviteCode: 'HOME7K',
          billingCycle: '2026-12',
        ),
      ],
    );
    final realtime = FakeRealtimeService()..subscribeWorkspace('ws-1');
    final container = ProviderContainer(
      overrides: [
        shoppingRepositoryProvider.overrideWithValue(fake),
        supabaseRealtimeServiceProvider.overrideWithValue(realtime),
      ],
    );
    addTearDown(() async {
      await realtime.dispose();
      container.dispose();
    });

    await container.read(shoppingControllerProvider.notifier).deleteWorkspace('ws-1');
    expect(realtime.subscribedWorkspaces, isEmpty);
    expect(container.read(shoppingControllerProvider).home, isEmpty);
  });
}
