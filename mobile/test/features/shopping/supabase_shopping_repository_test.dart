import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_workspace/core/network/app_exception.dart';
import 'package:my_workspace/features/shopping/data/supabase_shopping_repository.dart';
import 'package:my_workspace/features/shopping/domain/billing_cycle.dart';
import 'package:my_workspace/features/shopping/domain/decimals.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../helpers/fake_supabase_query.dart';

void main() {
  late MockSupabaseClient client;
  late MockGoTrueClient auth;
  late MockFunctionsClient functions;
  late MockSupabaseQueryBuilder workspacesTable;
  late MockSupabaseQueryBuilder ordersTable;
  late MockSupabaseQueryBuilder staplesTable;
  late SupabaseShoppingRepository repo;

  setUpAll(() {
    registerFallbackValue(<String, dynamic>{});
  });

  setUp(() {
    client = MockSupabaseClient();
    auth = MockGoTrueClient();
    functions = MockFunctionsClient();
    workspacesTable = MockSupabaseQueryBuilder();
    ordersTable = MockSupabaseQueryBuilder();
    staplesTable = MockSupabaseQueryBuilder();

    when(() => client.auth).thenReturn(auth);
    when(() => client.functions).thenReturn(functions);
    when(() => client.from('workspaces')).thenAnswer((_) => workspacesTable);
    when(() => client.from('orders')).thenAnswer((_) => ordersTable);
    when(() => client.from('staples')).thenAnswer((_) => staplesTable);

    repo = SupabaseShoppingRepository(client: client);
  });

  group('RPC wiring', () {
    test('createWorkspace calls create_workspace_with_member', () async {
      when(
        () => client.rpc<dynamic>(
          'create_workspace_with_member',
          params: any(named: 'params'),
        ),
      ).thenAnswer(
        (_) => FakePostgrestFilterBuilder<dynamic>({
          'id': 'ws-1',
          'name': 'Groceries',
          'type': 'recurring',
          'budget_amount': '500.00',
          'spent_amount': '0.00',
          'remaining_budget': '500.00',
          'renewal_day': 15,
          'invite_code': 'ABC12345',
          'billing_cycle': '2026-12',
          'pending_count': 0,
          'purchased_count': 0,
        }),
      );

      final created = await repo.createWorkspace(
        const WorkspaceDraft.recurring(
          name: 'Groceries',
          renewalDay: 15,
          budgetAmount: '500.00',
        ),
      );

      expect(created.id, 'ws-1');
      expect(created.kind, WorkspaceKind.recurring);
      expect(created.budgetAmount, '500.00');
      verify(
        () => client.rpc<dynamic>(
          'create_workspace_with_member',
          params: {
            'p_name': 'Groceries',
            'p_type': 'recurring',
            'p_budget_amount': 500.0,
            'p_renewal_day': 15,
            'p_alert_label': null,
          },
        ),
      ).called(1);
    });

    test('joinWorkspace calls join_workspace_by_code', () async {
      when(
        () => client.rpc<dynamic>(
          'join_workspace_by_code',
          params: any(named: 'params'),
        ),
      ).thenAnswer(
        (_) => FakePostgrestFilterBuilder<dynamic>({
          'id': 'ws-2',
          'name': 'Shared',
          'type': 'recurring',
          'budget_amount': '100.00',
          'spent_amount': '0.00',
          'remaining_budget': '100.00',
          'renewal_day': 1,
          'invite_code': 'JOINME01',
          'billing_cycle': '2026-12',
          'pending_count': 0,
          'purchased_count': 0,
        }),
      );

      final joined = await repo.joinWorkspace(' JOINME01 ');
      expect(joined.inviteCode, 'JOINME01');
      verify(
        () => client.rpc<dynamic>(
          'join_workspace_by_code',
          params: {'p_invite_code': 'JOINME01'},
        ),
      ).called(1);
    });

    test('joinWorkspaceByToken calls join_workspace_by_token', () async {
      const token =
          '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
      when(
        () => client.rpc<dynamic>(
          'join_workspace_by_token',
          params: any(named: 'params'),
        ),
      ).thenAnswer(
        (_) => FakePostgrestFilterBuilder<dynamic>({
          'id': 'ws-3',
          'name': 'Linked',
          'type': 'recurring',
          'budget_amount': '100.00',
          'spent_amount': '0.00',
          'remaining_budget': '100.00',
          'renewal_day': 1,
          'invite_code': 'LINK0001',
          'invite_token': token,
          'billing_cycle': '2026-12',
          'pending_count': 0,
          'purchased_count': 0,
        }),
      );

      final joined = await repo.joinWorkspaceByToken(' $token ');
      expect(joined.inviteToken, token);
      verify(
        () => client.rpc<dynamic>(
          'join_workspace_by_token',
          params: {'p_invite_token': token},
        ),
      ).called(1);
    });

    test('rotateInviteToken calls rotate_invite_token', () async {
      const next =
          'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff';
      when(
        () => client.rpc<dynamic>(
          'rotate_invite_token',
          params: any(named: 'params'),
        ),
      ).thenAnswer(
        (_) => FakePostgrestFilterBuilder<dynamic>({
          'id': 'ws-1',
          'name': 'Groceries',
          'type': 'recurring',
          'budget_amount': '100.00',
          'spent_amount': '0.00',
          'remaining_budget': '100.00',
          'renewal_day': 1,
          'invite_code': 'HOME7K2A',
          'invite_token': next,
          'billing_cycle': '2026-12',
          'pending_count': 0,
          'purchased_count': 0,
        }),
      );

      final rotated = await repo.rotateInviteToken('ws-1');
      expect(rotated.inviteToken, next);
      verify(
        () => client.rpc<dynamic>(
          'rotate_invite_token',
          params: {'p_workspace_id': 'ws-1'},
        ),
      ).called(1);
    });

    test('purchase calls purchase_order and maps price from unit_price',
        () async {
      when(
        () => client.rpc<dynamic>(
          'purchase_order',
          params: any(named: 'params'),
        ),
      ).thenAnswer(
        (_) => FakePostgrestFilterBuilder<dynamic>({
          'order': {
            'id': 'order-1',
            'workspace_id': 'ws-1',
            'workspace_name': 'Groceries',
            'name': 'Milk',
            'status': 'purchased',
            'billing_cycle': '2026-12',
            'quantity': '2.000',
            'unit_price': '12.50',
            'created_by': 'user-1',
            'purchased_by': 'user-1',
          },
          'workspace': {
            'id': 'ws-1',
            'spent_amount': '25.00',
            'remaining_budget': '475.00',
            'billing_cycle': '2026-12',
          },
        }),
      );

      final result = await repo.purchase(
        workspaceId: 'ws-1',
        orderId: 'order-1',
        quantity: '2.000',
        price: '12.50',
      );

      expect(result.order.price, '12.50');
      expect(result.workspace.spentAmount, '25.00');
      verify(
        () => client.rpc<dynamic>(
          'purchase_order',
          params: {
            'p_order_id': 'order-1',
            'p_workspace_id': 'ws-1',
            'p_quantity': 2.0,
            'p_unit_price': 12.5,
          },
        ),
      ).called(1);
    });
  });

  group('visibility and computed budget', () {
    test('listHome keeps recurring and current one_time, drops ended one_time',
        () async {
      final currentCycle = BillingCycle.fromDate(DateTime.now().toUtc());
      when(() => workspacesTable.select(any())).thenAnswer(
        (_) => FakePostgrestFilterBuilder<sb.PostgrestList>([
          {
            'id': 'ws-recurring',
            'name': 'Home',
            'type': 'recurring',
            'budget_amount': 100,
            'renewal_day': 1,
            'active_month': currentCycle,
            'invite_code': 'REC00001',
            'created_at': '2026-01-01T00:00:00Z',
          },
          {
            'id': 'ws-current',
            'name': 'Party',
            'type': 'one_time',
            'budget_amount': 50,
            'renewal_day': null,
            'active_month': currentCycle,
            'invite_code': 'CUR00001',
            'created_at': '2026-01-02T00:00:00Z',
          },
          {
            'id': 'ws-ended',
            'name': 'Old',
            'type': 'one_time',
            'budget_amount': 20,
            'renewal_day': null,
            'active_month': '2024-01',
            'invite_code': 'OLD00001',
            'created_at': '2026-01-03T00:00:00Z',
          },
        ]),
      );
      when(() => ordersTable.select(any())).thenAnswer(
        (_) => FakePostgrestFilterBuilder<sb.PostgrestList>([]),
      );

      final home = await repo.listHome();
      expect(home.map((w) => w.id), ['ws-recurring', 'ws-current']);
      expect(home.any((w) => w.id == 'ws-ended'), isFalse);
    });

    test('getWorkspace computes spent, remaining, and order counts via Decimals',
        () async {
      when(() => workspacesTable.select(any())).thenAnswer(
        (_) => FakePostgrestFilterBuilder<sb.PostgrestList>({
          'id': 'ws-1',
          'name': 'Groceries',
          'type': 'recurring',
          'budget_amount': 500,
          'renewal_day': 1,
          'active_month': '2026-12',
          'invite_code': 'HOME7K',
          'created_at': '2026-01-01T00:00:00Z',
        }),
      );
      when(() => ordersTable.select(any())).thenAnswer(
        (_) => FakePostgrestFilterBuilder<sb.PostgrestList>([
          {
            'status': 'purchased',
            'quantity': 2,
            'unit_price': 12.5,
          },
          {
            'status': 'purchased',
            'quantity': 1,
            'unit_price': 10,
          },
          {
            'status': 'pending',
            'quantity': null,
            'unit_price': null,
          },
          {
            'status': 'pending',
            'quantity': null,
            'unit_price': null,
          },
        ]),
      );

      final workspace = await repo.getWorkspace('ws-1');
      expect(workspace.spentAmount, '35.00');
      expect(workspace.remainingBudget, '465.00');
      expect(workspace.pendingCount, 2);
      expect(workspace.purchasedCount, 2);
      expect(
        Decimals.moneyToCents(workspace.spentAmount),
        Decimals.lineTotalCents('2.000', '12.50')! +
            Decimals.lineTotalCents('1.000', '10.00')!,
      );
    });

    test('computed spend is capped at NUMERIC(12,2) overflow bound', () async {
      when(() => workspacesTable.select(any())).thenAnswer(
        (_) => FakePostgrestFilterBuilder<sb.PostgrestList>({
          'id': 'ws-1',
          'name': 'Cap',
          'type': 'recurring',
          'budget_amount': 1,
          'renewal_day': 1,
          'active_month': '2026-12',
          'invite_code': 'CAP00001',
          'created_at': '2026-01-01T00:00:00Z',
        }),
      );
      when(() => ordersTable.select(any())).thenAnswer(
        (_) => FakePostgrestFilterBuilder<sb.PostgrestList>([
          {
            'status': 'purchased',
            'quantity': 999999999.999,
            'unit_price': 9999999999.99,
          },
          {
            'status': 'purchased',
            'quantity': 999999999.999,
            'unit_price': 9999999999.99,
          },
        ]),
      );

      final workspace = await repo.getWorkspace('ws-1');
      expect(
        Decimals.moneyToCents(workspace.spentAmount),
        Decimals.maxMoneyCents,
      );
    });
  });

  group('staples blocked for one_time', () {
    test('createStaple maps recurring-only DB error to validation', () async {
      when(() => auth.currentUser).thenReturn(
        sb.User(
          id: 'user-1',
          appMetadata: const {},
          userMetadata: const {},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00Z',
        ),
      );
      when(() => staplesTable.insert(any())).thenAnswer(
        (_) => FakePostgrestFilterBuilder<sb.PostgrestList>(
          null,
          error: const sb.PostgrestException(
            message: 'staples are allowed only on recurring workspaces',
            code: 'P0001',
          ),
        ),
      );

      await expectLater(
        repo.createStaple(
          workspaceId: 'ws-one-time',
          name: 'Milk',
          defaultQty: '1.000',
        ),
        throwsA(
          isA<AppException>()
              .having((e) => e.type, 'type', AppExceptionType.validation)
              .having(
                (e) => e.message,
                'message',
                contains('staples are allowed only on recurring'),
              ),
        ),
      );
    });
  });

  group('updateWorkspace alert_label partial updates', () {
    Map<String, dynamic> workspaceRow({String? alertLabel}) => {
          'id': 'ws-1',
          'name': 'Groceries',
          'type': 'recurring',
          'budget_amount': 500,
          'renewal_day': 15,
          'active_month': '2026-12',
          'invite_code': 'HOME7K',
          'alert_label': alertLabel,
          'created_at': '2026-01-01T00:00:00Z',
        };

    void stubUpdateReturning(Map<String, dynamic> row) {
      when(() => workspacesTable.update(any())).thenAnswer(
        (_) => FakePostgrestFilterBuilder<sb.PostgrestList>(row),
      );
      when(() => ordersTable.select(any())).thenAnswer(
        (_) => FakePostgrestFilterBuilder<sb.PostgrestList>(<Map<String, dynamic>>[]),
      );
    }

    test('omits alert_label when setAlertLabel is false', () async {
      stubUpdateReturning(workspaceRow(alertLabel: "I'm at the supermarket"));

      final updated = await repo.updateWorkspace(
        id: 'ws-1',
        name: 'Renamed',
      );

      final captured = verify(() => workspacesTable.update(captureAny()))
          .captured
          .single as Map<String, dynamic>;
      expect(captured.containsKey('alert_label'), isFalse);
      expect(captured['name'], 'Renamed');
      expect(updated.alertLabel, "I'm at the supermarket");
    });

    test('sets alert_label when setAlertLabel is true', () async {
      stubUpdateReturning(workspaceRow(alertLabel: "I'm at the airport"));

      final updated = await repo.updateWorkspace(
        id: 'ws-1',
        alertLabel: "I'm at the airport",
        setAlertLabel: true,
      );

      final captured = verify(() => workspacesTable.update(captureAny()))
          .captured
          .single as Map<String, dynamic>;
      expect(captured['alert_label'], "I'm at the airport");
      expect(updated.alertLabel, "I'm at the airport");
    });

    test('clears alert_label when setAlertLabel is true and value is null',
        () async {
      stubUpdateReturning(workspaceRow());

      final updated = await repo.updateWorkspace(
        id: 'ws-1',
        alertLabel: null,
        setAlertLabel: true,
      );

      final captured = verify(() => workspacesTable.update(captureAny()))
          .captured
          .single as Map<String, dynamic>;
      expect(captured.containsKey('alert_label'), isTrue);
      expect(captured['alert_label'], isNull);
      expect(updated.hasAlertLabel, isFalse);
    });
  });

  group('notifyShopping', () {
    test('invokes notify-shopping Edge Function', () async {
      when(
        () => functions.invoke('notify-shopping', body: any(named: 'body')),
      ).thenAnswer(
        (_) async => sb.FunctionResponse(status: 200, data: {'ok': true}),
      );

      await repo.notifyShopping('ws-1');
      verify(
        () => functions.invoke(
          'notify-shopping',
          body: {'workspace_id': 'ws-1'},
        ),
      ).called(1);
    });

    test('maps FunctionException', () async {
      when(
        () => functions.invoke('notify-shopping', body: any(named: 'body')),
      ).thenThrow(
        const sb.FunctionException(
          status: 403,
          details: {'message': 'Forbidden'},
        ),
      );

      await expectLater(
        repo.notifyShopping('ws-1'),
        throwsA(
          isA<AppException>()
              .having((e) => e.type, 'type', AppExceptionType.forbidden)
              .having((e) => e.statusCode, 'statusCode', 403),
        ),
      );
    });
  });

  group('exception mapping', () {
    test('maps PostgrestException variants', () {
      expect(
        SupabaseShoppingRepository.mapPostgrestException(
          const sb.PostgrestException(message: 'dup', code: '23505'),
        ).type,
        AppExceptionType.conflict,
      );
      expect(
        SupabaseShoppingRepository.mapPostgrestException(
          const sb.PostgrestException(message: 'rls', code: '42501'),
        ).type,
        AppExceptionType.forbidden,
      );
      expect(
        SupabaseShoppingRepository.mapPostgrestException(
          const sb.PostgrestException(message: 'missing', code: 'PGRST116'),
        ).type,
        AppExceptionType.notFound,
      );
      expect(
        SupabaseShoppingRepository.mapPostgrestException(
          const sb.PostgrestException(message: 'overflow', code: '22003'),
        ).type,
        AppExceptionType.validation,
      );
    });

    test('maps AuthException and FunctionException', () {
      expect(
        SupabaseShoppingRepository.mapAuthException(
          const sb.AuthException('nope', statusCode: '401'),
        ).type,
        AppExceptionType.unauthorized,
      );
      expect(
        SupabaseShoppingRepository.mapFunctionException(
          const sb.FunctionException(status: 500, details: 'boom'),
        ).statusCode,
        500,
      );
    });
  });
}
