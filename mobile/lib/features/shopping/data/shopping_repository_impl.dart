import 'package:dio/dio.dart';

import '../../../core/network/app_exception.dart';
import '../domain/billing_cycle.dart';
import '../domain/json_values.dart';
import '../domain/shop_order.dart';
import '../domain/shopping_repository.dart';
import '../domain/workspace.dart';

class ShoppingRepositoryImpl implements ShoppingRepository {
  ShoppingRepositoryImpl({required Dio dio}) : _dio = dio;

  final Dio _dio;

  @override
  Future<List<Workspace>> listHome() async {
    final data = await _get('/workspaces', query: const {'view': 'home'});
    return [for (final item in jsonMapList(data['items'])) Workspace.fromJson(item)];
  }

  @override
  Future<Workspace> createWorkspace(WorkspaceDraft draft) async {
    final body = <String, dynamic>{
      'name': draft.name.trim(),
      'type': draft.type == WorkspaceKind.recurring ? 'recurring' : 'one_time',
      'budget_amount': draft.budgetAmount.trim().isEmpty
          ? '0.00'
          : draft.budgetAmount.trim(),
      'alert_label': draft.normalizedAlertLabel,
    };
    if (draft.type == WorkspaceKind.recurring) {
      body['renewal_day'] = draft.renewalDay;
    } else {
      body['active_month'] = draft.activeMonth;
    }
    return Workspace.fromJson(await _post('/workspaces', body));
  }

  @override
  Future<Workspace> joinWorkspace(String inviteCode) async {
    return Workspace.fromJson(
      await _post('/workspaces/join', {'invite_code': inviteCode.trim()}),
    );
  }

  @override
  Future<Workspace> joinWorkspaceByToken(String inviteToken) async {
    // Legacy Go API has no invite-token endpoint; degrade to typed-code flow.
    throw const AppException(
      type: AppExceptionType.validation,
      code: 'invite_link_unsupported',
      message:
          'Invite links require Supabase. Use the invite code instead.',
    );
  }

  @override
  Future<Workspace> rotateInviteToken(String workspaceId) async {
    throw const AppException(
      type: AppExceptionType.validation,
      code: 'invite_link_unsupported',
      message:
          'Invite link reset requires Supabase. Share the invite code instead.',
    );
  }

  @override
  Future<Workspace> getWorkspace(String id) async {
    return Workspace.fromJson(await _get('/workspaces/$id'));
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
    return Workspace.fromJson(
      await _send(
        () => _dio.patch<Map<String, dynamic>>(
          '/workspaces/$id',
          data: {
            'name': ?name,
            'budget_amount': ?budgetAmount,
            'renewal_day': ?renewalDay,
            if (setAlertLabel)
              'alert_label': WorkspaceDraft.normalizeAlertLabel(alertLabel),
          },
        ),
      ),
    );
  }

  @override
  Future<void> deleteWorkspace(String id) => _empty(_dio.delete<void>(
        '/workspaces/$id',
        options: Options(responseType: ResponseType.plain),
      ));

  @override
  Future<List<WorkspaceMember>> listMembers(String workspaceId) async {
    final data = await _get('/workspaces/$workspaceId/members');
    return [
      for (final item in jsonMapList(data['items']))
        WorkspaceMember.fromJson(item),
    ];
  }

  @override
  Future<List<Staple>> listStaples(String workspaceId) async {
    final data = await _get('/workspaces/$workspaceId/staples');
    return [for (final item in jsonMapList(data['items'])) Staple.fromJson(item)];
  }

  @override
  Future<Staple> createStaple({
    required String workspaceId,
    required String name,
    required String defaultQty,
    String? notes,
  }) async {
    return Staple.fromJson(
      await _post('/workspaces/$workspaceId/staples', {
        'name': name.trim(),
        'default_qty': defaultQty,
        'notes': ?notes,
      }),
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
    return Staple.fromJson(
      await _send(
        () => _dio.patch<Map<String, dynamic>>(
          '/workspaces/$workspaceId/staples/$stapleId',
          data: {
            'name': name.trim(),
            'default_qty': defaultQty,
            'notes': notes,
          },
        ),
      ),
    );
  }

  @override
  Future<void> deleteStaple({
    required String workspaceId,
    required String stapleId,
  }) =>
      _empty(_dio.delete<void>(
        '/workspaces/$workspaceId/staples/$stapleId',
        options: Options(responseType: ResponseType.plain),
      ));

  @override
  Future<({String billingCycle, List<ShopOrder> items})> listOrders({
    required String workspaceId,
    required String billingCycle,
  }) async {
    final data = await _get(
      '/workspaces/$workspaceId/orders',
      query: {'billing_cycle': billingCycle},
    );
    return (
      billingCycle: jsonString(data['billing_cycle'], fallback: billingCycle),
      items: [for (final item in jsonMapList(data['items'])) ShopOrder.fromJson(item)],
    );
  }

  @override
  Future<List<ShopOrder>> listPending() async {
    final data = await _get('/orders/pending');
    return [for (final item in jsonMapList(data['items'])) ShopOrder.fromJson(item)];
  }

  @override
  Future<ShopOrder> createOrder({
    required String workspaceId,
    required String name,
    required String billingCycle,
  }) async {
    return ShopOrder.fromJson(
      await _post('/workspaces/$workspaceId/orders', {
        'name': name.trim(),
        'billing_cycle': billingCycle,
      }),
    );
  }

  @override
  Future<ShopOrder> updateOrder({
    required String workspaceId,
    required String orderId,
    required String name,
  }) async {
    return ShopOrder.fromJson(
      await _send(
        () => _dio.patch<Map<String, dynamic>>(
          '/workspaces/$workspaceId/orders/$orderId',
          data: {'name': name.trim()},
        ),
      ),
    );
  }

  @override
  Future<PurchaseResult> purchase({
    required String workspaceId,
    required String orderId,
    required String quantity,
    required String price,
  }) async {
    final data = await _post(
      '/workspaces/$workspaceId/orders/$orderId/purchase',
      {'quantity': quantity, 'price': price},
    );
    return PurchaseResult(
      order: ShopOrder.fromJson(jsonMap(data['order'])),
      workspace: WorkspaceBudget.fromJson(jsonMap(data['workspace'])),
    );
  }

  @override
  Future<void> deleteOrder({
    required String workspaceId,
    required String orderId,
  }) =>
      _empty(_dio.delete<void>(
        '/workspaces/$workspaceId/orders/$orderId',
        options: Options(responseType: ResponseType.plain),
      ));

  @override
  Future<void> notifyShopping(String workspaceId) async {
    await _post('/workspaces/$workspaceId/notify-shopping', const {});
  }

  Future<Map<String, dynamic>> _get(
    String path, {
    Map<String, dynamic>? query,
  }) {
    return _send(
      () => _dio.get<Map<String, dynamic>>(path, queryParameters: query),
    );
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) {
    return _send(() => _dio.post<Map<String, dynamic>>(path, data: body));
  }

  Future<Map<String, dynamic>> _send(
    Future<Response<Map<String, dynamic>>> Function() send,
  ) async {
    try {
      final response = await send();
      return response.data ?? const {};
    } on DioException catch (error) {
      throw AppException.fromDio(error);
    }
  }

  Future<void> _empty(Future<Response<void>> send) async {
    try {
      await send;
    } on DioException catch (error) {
      throw AppException.fromDio(error);
    }
  }
}
