import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/network/app_exception.dart';
import '../domain/billing_cycle.dart';
import '../domain/decimals.dart';
import '../domain/json_values.dart';
import '../domain/shop_order.dart';
import '../domain/shopping_repository.dart';
import '../domain/workspace.dart';

/// Supabase implementation of [ShoppingRepository] using direct queries,
/// RPCs, and the `notify-shopping` Edge Function.
class SupabaseShoppingRepository implements ShoppingRepository {
  SupabaseShoppingRepository({required sb.SupabaseClient client})
      : _client = client;

  final sb.SupabaseClient _client;

  @override
  Future<List<Workspace>> listHome() async {
    return _guard(() async {
      final now = DateTime.now().toUtc();
      final currentCycle = BillingCycle.fromDate(now);

      final rows = await _client
          .from('workspaces')
          .select(
            '''
            id, name, type, budget_amount, renewal_day, active_month,
            invite_code, invite_token, alert_label, created_at
            ''',
          )
          .order('created_at', ascending: true);

      final workspaces = <Workspace>[];
      for (final row in rows) {
        final workspace = await _buildWorkspace(
          Map<String, dynamic>.from(row),
          currentCycle,
        );
        if (workspace.isVisibleOnHome(now)) {
          workspaces.add(workspace);
        }
      }

      return workspaces;
    });
  }

  @override
  Future<Workspace> createWorkspace(WorkspaceDraft draft) async {
    return _guard(() async {
      final response = await _client.rpc<dynamic>(
        'create_workspace_with_member',
        params: {
          'p_name': draft.name.trim(),
          'p_type': draft.type == WorkspaceKind.recurring ? 'recurring' : 'one_time',
          'p_budget_amount': draft.budgetAmount.trim().isEmpty
              ? null
              : num.parse(draft.budgetAmount.trim()),
          'p_renewal_day': draft.renewalDay,
          'p_alert_label': draft.normalizedAlertLabel,
        },
      );

      if (response is! Map) {
        throw const AppException(
          type: AppExceptionType.server,
          code: 'invalid_rpc_response',
          message: 'RPC did not return expected workspace JSON.',
        );
      }

      return Workspace.fromJson(Map<String, dynamic>.from(response));
    });
  }

  @override
  Future<Workspace> joinWorkspace(String inviteCode) async {
    return _guard(() async {
      final response = await _client.rpc<dynamic>(
        'join_workspace_by_code',
        params: {'p_invite_code': inviteCode.trim()},
      );

      if (response is! Map) {
        throw const AppException(
          type: AppExceptionType.server,
          code: 'invalid_rpc_response',
          message: 'RPC did not return expected workspace JSON.',
        );
      }

      return Workspace.fromJson(Map<String, dynamic>.from(response));
    });
  }

  @override
  Future<Workspace> joinWorkspaceByToken(String inviteToken) async {
    return _guard(() async {
      final response = await _client.rpc<dynamic>(
        'join_workspace_by_token',
        params: {'p_invite_token': inviteToken.trim()},
      );

      if (response is! Map) {
        throw const AppException(
          type: AppExceptionType.server,
          code: 'invalid_rpc_response',
          message: 'RPC did not return expected workspace JSON.',
        );
      }

      return Workspace.fromJson(Map<String, dynamic>.from(response));
    });
  }

  @override
  Future<Workspace> rotateInviteToken(String workspaceId) async {
    return _guard(() async {
      final response = await _client.rpc<dynamic>(
        'rotate_invite_token',
        params: {'p_workspace_id': workspaceId},
      );

      if (response is! Map) {
        throw const AppException(
          type: AppExceptionType.server,
          code: 'invalid_rpc_response',
          message: 'RPC did not return expected workspace JSON.',
        );
      }

      return Workspace.fromJson(Map<String, dynamic>.from(response));
    });
  }

  @override
  Future<Workspace> getWorkspace(String id) async {
    return _guard(() async {
      final row = await _client
          .from('workspaces')
          .select(
            '''
            id, name, type, budget_amount, renewal_day, active_month,
            invite_code, invite_token, alert_label, created_at
            ''',
          )
          .eq('id', id)
          .single();

      final workspace = Map<String, dynamic>.from(row);
      final cycle = _computeBillingCycle(workspace);
      return _buildWorkspace(workspace, cycle);
    });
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
    return _guard(() async {
      final payload = <String, dynamic>{};
      if (name != null) payload['name'] = name.trim();
      if (budgetAmount != null) {
        payload['budget_amount'] = num.parse(budgetAmount.trim());
      }
      if (renewalDay != null) payload['renewal_day'] = renewalDay;
      if (setAlertLabel) {
        payload['alert_label'] = WorkspaceDraft.normalizeAlertLabel(alertLabel);
      }

      final row = await _client
          .from('workspaces')
          .update(payload)
          .eq('id', id)
          .select(
            '''
            id, name, type, budget_amount, renewal_day, active_month,
            invite_code, invite_token, alert_label, created_at
            ''',
          )
          .single();

      final workspace = Map<String, dynamic>.from(row);
      final cycle = _computeBillingCycle(workspace);
      return _buildWorkspace(workspace, cycle);
    });
  }

  @override
  Future<void> deleteWorkspace(String id) async {
    await _guard(() => _client.from('workspaces').delete().eq('id', id));
  }

  @override
  Future<List<WorkspaceMember>> listMembers(String workspaceId) async {
    return _guard(() async {
      final rows = await _client
          .from('workspace_members')
          .select('profiles!inner(id, display_name), joined_at')
          .eq('workspace_id', workspaceId)
          .order('joined_at', ascending: true);

      return [
        for (final row in rows)
          WorkspaceMember.fromJson({
            'user_id': row['profiles']['id'],
            'display_name': row['profiles']['display_name'],
            'joined_at': row['joined_at'],
          }),
      ];
    });
  }

  @override
  Future<List<Staple>> listStaples(String workspaceId) async {
    return _guard(() async {
      final rows = await _client
          .from('staples')
          .select('id, workspace_id, name, default_qty, notes, created_at')
          .eq('workspace_id', workspaceId)
          .order('name', ascending: true);

      return [
        for (final row in rows) Staple.fromJson(Map<String, dynamic>.from(row)),
      ];
    });
  }

  @override
  Future<Staple> createStaple({
    required String workspaceId,
    required String name,
    required String defaultQty,
    String? notes,
  }) async {
    return _guard(() async {
      final userId = _requireAuth();
      final row = await _client
          .from('staples')
          .insert({
            'workspace_id': workspaceId,
            'name': name.trim(),
            'default_qty': num.parse(defaultQty),
            'notes': notes?.isNotEmpty == true ? notes : null,
            'created_by': userId,
          })
          .select('id, workspace_id, name, default_qty, notes, created_at')
          .single();

      return Staple.fromJson(Map<String, dynamic>.from(row));
    });
  }

  @override
  Future<Staple> updateStaple({
    required String workspaceId,
    required String stapleId,
    required String name,
    required String defaultQty,
    String? notes,
  }) async {
    return _guard(() async {
      final row = await _client
          .from('staples')
          .update({
            'name': name.trim(),
            'default_qty': num.parse(defaultQty),
            'notes': notes?.isNotEmpty == true ? notes : null,
          })
          .eq('id', stapleId)
          .eq('workspace_id', workspaceId)
          .select('id, workspace_id, name, default_qty, notes, created_at')
          .single();

      return Staple.fromJson(Map<String, dynamic>.from(row));
    });
  }

  @override
  Future<void> deleteStaple({
    required String workspaceId,
    required String stapleId,
  }) async {
    await _guard(() => _client
        .from('staples')
        .delete()
        .eq('id', stapleId)
        .eq('workspace_id', workspaceId));
  }

  @override
  Future<({String billingCycle, List<ShopOrder> items})> listOrders({
    required String workspaceId,
    required String billingCycle,
  }) async {
    return _guard(() async {
      final rows = await _client
          .from('orders')
          .select(
            '''
            id, workspace_id, name, status, billing_cycle, quantity, 
            unit_price, staple_id, created_by, purchased_by, 
            purchased_at, created_at
            ''',
          )
          .eq('workspace_id', workspaceId)
          .eq('billing_cycle', billingCycle)
          .order('created_at', ascending: true);

      final workspace = await _client
          .from('workspaces')
          .select('name')
          .eq('id', workspaceId)
          .single();

      final workspaceName = jsonString(workspace['name']);

      return (
        billingCycle: billingCycle,
        items: [
          for (final row in rows)
            ShopOrder.fromJson({
              ...Map<String, dynamic>.from(row),
              'workspace_name': workspaceName,
              'price': row['unit_price'],
            }),
        ],
      );
    });
  }

  @override
  Future<List<ShopOrder>> listPending() async {
    return _guard(() async {
      final rows = await _client
          .from('orders')
          .select(
            '''
            id, workspace_id, workspaces!inner(name), name, status, 
            billing_cycle, quantity, unit_price, staple_id, created_by, 
            purchased_by, purchased_at, created_at
            ''',
          )
          .eq('status', 'pending')
          .order('created_at', ascending: true);

      return [
        for (final row in rows)
          ShopOrder.fromJson({
            'id': row['id'],
            'workspace_id': row['workspace_id'],
            'workspace_name': row['workspaces']['name'],
            'name': row['name'],
            'status': row['status'],
            'billing_cycle': row['billing_cycle'],
            'quantity': row['quantity'],
            'price': row['unit_price'],
            'staple_id': row['staple_id'],
            'created_by': row['created_by'],
            'purchased_by': row['purchased_by'],
            'purchased_at': row['purchased_at'],
            'created_at': row['created_at'],
          }),
      ];
    });
  }

  @override
  Future<ShopOrder> createOrder({
    required String workspaceId,
    required String name,
    required String billingCycle,
  }) async {
    return _guard(() async {
      final userId = _requireAuth();
      final row = await _client
          .from('orders')
          .insert({
            'workspace_id': workspaceId,
            'name': name.trim(),
            'billing_cycle': billingCycle,
            'status': 'pending',
            'created_by': userId,
          })
          .select(
            '''
            id, workspace_id, name, status, billing_cycle, quantity, 
            unit_price, staple_id, created_by, purchased_by, 
            purchased_at, created_at
            ''',
          )
          .single();

      final workspace = await _client
          .from('workspaces')
          .select('name')
          .eq('id', workspaceId)
          .single();

      return ShopOrder.fromJson({
        ...Map<String, dynamic>.from(row),
        'workspace_name': jsonString(workspace['name']),
        'price': row['unit_price'],
      });
    });
  }

  @override
  Future<ShopOrder> updateOrder({
    required String workspaceId,
    required String orderId,
    required String name,
  }) async {
    return _guard(() async {
      final row = await _client
          .from('orders')
          .update({'name': name.trim()})
          .eq('id', orderId)
          .eq('workspace_id', workspaceId)
          .select(
            '''
            id, workspace_id, name, status, billing_cycle, quantity, 
            unit_price, staple_id, created_by, purchased_by, 
            purchased_at, created_at
            ''',
          )
          .single();

      final workspace = await _client
          .from('workspaces')
          .select('name')
          .eq('id', workspaceId)
          .single();

      return ShopOrder.fromJson({
        ...Map<String, dynamic>.from(row),
        'workspace_name': jsonString(workspace['name']),
        'price': row['unit_price'],
      });
    });
  }

  @override
  Future<PurchaseResult> purchase({
    required String workspaceId,
    required String orderId,
    required String quantity,
    required String price,
  }) async {
    return _guard(() async {
      final response = await _client.rpc<dynamic>(
        'purchase_order',
        params: {
          'p_order_id': orderId,
          'p_workspace_id': workspaceId,
          'p_quantity': num.parse(quantity),
          'p_unit_price': num.parse(price),
        },
      );

      if (response is! Map) {
        throw const AppException(
          type: AppExceptionType.server,
          code: 'invalid_rpc_response',
          message: 'Purchase RPC did not return expected JSON.',
        );
      }

      final result = Map<String, dynamic>.from(response);
      final orderData = jsonMap(result['order']);
      final workspaceData = jsonMap(result['workspace']);

      return PurchaseResult(
        order: ShopOrder.fromJson({
          ...orderData,
          'price': orderData['unit_price'],
        }),
        workspace: WorkspaceBudget.fromJson(workspaceData),
      );
    });
  }

  @override
  Future<void> deleteOrder({
    required String workspaceId,
    required String orderId,
  }) async {
    await _guard(() => _client
        .from('orders')
        .delete()
        .eq('id', orderId)
        .eq('workspace_id', workspaceId));
  }

  @override
  Future<void> notifyShopping(String workspaceId) async {
    await _guard(() async {
      final response = await _client.functions.invoke(
        'notify-shopping',
        body: {'workspace_id': workspaceId},
      );

      if (response.status >= 400) {
        throw AppException(
          type: AppException.typeForStatus(response.status),
          code: 'notify_shopping_failed',
          message: _extractErrorMessage(response.data) ??
              'Edge function request failed.',
          statusCode: response.status,
        );
      }
    });
  }

  String _requireAuth() {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw const AppException(
        type: AppExceptionType.unauthorized,
        code: 'unauthenticated',
        message: 'No authenticated user.',
        statusCode: 401,
      );
    }
    return userId;
  }

  String _computeBillingCycle(Map<String, dynamic> workspace) {
    final activeMonth = workspace['active_month'];
    if (activeMonth is String && activeMonth.isNotEmpty) {
      return activeMonth;
    }
    return BillingCycle.fromDate(DateTime.now().toUtc());
  }

  Future<Workspace> _buildWorkspace(
    Map<String, dynamic> workspace,
    String billingCycle,
  ) async {
    final workspaceId = jsonString(workspace['id']);
    final orders = await _client
        .from('orders')
        .select('status, quantity, unit_price')
        .eq('workspace_id', workspaceId)
        .eq('billing_cycle', billingCycle);

    var spentCents = 0;
    var pendingCount = 0;
    var purchasedCount = 0;

    for (final order in orders) {
      final status = order['status'];
      if (status == 'purchased') {
        purchasedCount++;
        final lineCents = Decimals.lineTotalCents(
          order['quantity']?.toString() ?? '',
          order['unit_price']?.toString() ?? '',
        );
        if (lineCents != null) {
          // Cap accumulated spend at NUMERIC(12, 2) so overflow never wraps.
          final next = spentCents + lineCents;
          spentCents = next > Decimals.maxMoneyCents
              ? Decimals.maxMoneyCents
              : next;
        }
      } else if (status == 'pending') {
        pendingCount++;
      }
    }

    final budgetText = workspace['budget_amount']?.toString() ?? '0.00';
    final budgetCents = Decimals.moneyToCents(budgetText) ?? 0;
    final remainingCents = budgetCents - spentCents;

    return Workspace(
      id: workspaceId,
      name: jsonString(workspace['name']),
      kind: workspace['type'] == 'one_time'
          ? WorkspaceKind.oneTime
          : WorkspaceKind.recurring,
      renewalDay: jsonInt(workspace['renewal_day']),
      activeMonth: jsonStringOrNull(workspace['active_month']),
      alertLabel: WorkspaceDraft.normalizeAlertLabel(
        jsonStringOrNull(workspace['alert_label']),
      ),
      budgetAmount: Decimals.centsToMoney(budgetCents),
      spentAmount: Decimals.centsToMoney(spentCents),
      remainingBudget: Decimals.centsToMoney(remainingCents),
      inviteCode: jsonString(workspace['invite_code']),
      inviteToken: jsonStringOrNull(workspace['invite_token']),
      billingCycle: billingCycle,
      pendingCount: pendingCount,
      purchasedCount: purchasedCount,
      createdAt: jsonDate(workspace['created_at']),
    );
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on AppException {
      rethrow;
    } on sb.AuthException catch (e) {
      throw mapAuthException(e);
    } on sb.PostgrestException catch (e) {
      throw mapPostgrestException(e);
    } on sb.FunctionException catch (e) {
      throw mapFunctionException(e);
    } catch (e) {
      throw AppException(
        type: AppExceptionType.unknown,
        code: 'unknown',
        message: e.toString(),
      );
    }
  }

  /// Maps a Supabase [sb.AuthException] to [AppException].
  static AppException mapAuthException(sb.AuthException e) {
    final status = int.tryParse(e.statusCode ?? '');
    final code = e.code ?? 'auth_error';
    return AppException(
      type: status != null
          ? AppException.typeForStatus(status)
          : AppExceptionType.unauthorized,
      code: code,
      message: e.message,
      statusCode: status,
    );
  }

  /// Maps a Supabase [sb.PostgrestException] to [AppException].
  static AppException mapPostgrestException(sb.PostgrestException e) {
    final code = e.code ?? 'postgrest_error';
    final lowerMessage = e.message.toLowerCase();
    final AppExceptionType type;
    if (lowerMessage.contains('staples are allowed only on recurring')) {
      type = AppExceptionType.validation;
    } else {
      switch (code) {
        case '23505':
          type = AppExceptionType.conflict;
        case '42501':
          type = AppExceptionType.forbidden;
        case 'PGRST116':
          type = AppExceptionType.notFound;
        case '22P02':
        case '23514':
        case '23502':
        case '22023':
        case '22003':
        case 'P0001':
        case 'P0002':
          type = AppExceptionType.validation;
        default:
          type = AppExceptionType.server;
      }
    }

    return AppException(
      type: type,
      code: code,
      message: e.message,
    );
  }

  /// Maps a Supabase [sb.FunctionException] to [AppException].
  static AppException mapFunctionException(sb.FunctionException e) {
    return AppException(
      type: AppException.typeForStatus(e.status),
      code: 'function_error',
      message: _extractErrorMessage(e.details) ??
          e.reasonPhrase ??
          'Edge function failed.',
      statusCode: e.status,
    );
  }

  static String? _extractErrorMessage(Object? data) {
    if (data is Map) {
      final error = data['error'];
      if (error is Map && error['message'] is String) {
        return error['message'] as String;
      }
      if (data['message'] is String) {
        return data['message'] as String;
      }
    }
    if (data is String && data.isNotEmpty) {
      return data;
    }
    return null;
  }
}
