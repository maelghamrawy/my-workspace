import 'billing_cycle.dart';
import 'shop_order.dart';
import 'workspace.dart';

/// Port for workspace, order, and staple calls. The UI depends on this,
/// not on Dio.
abstract class ShoppingRepository {
  Future<List<Workspace>> listHome();

  Future<Workspace> createWorkspace(WorkspaceDraft draft);

  Future<Workspace> joinWorkspace(String inviteCode);

  /// Joins via the unguessable invite deep-link token.
  ///
  /// Go-API fallback implementations should throw an exception with code
  /// `invite_link_unsupported` so the UI can degrade to the typed-code flow.
  Future<Workspace> joinWorkspaceByToken(String inviteToken);

  /// Replaces [Workspace.inviteToken] so prior deep links stop working.
  /// Typed [Workspace.inviteCode] is unchanged.
  ///
  /// Go-API fallback should throw `invite_link_unsupported`.
  Future<Workspace> rotateInviteToken(String workspaceId);

  Future<Workspace> getWorkspace(String id);

  /// Updates workspace fields. [alertLabel] is applied only when
  /// [setAlertLabel] is true (null clears; omit leaves the column unchanged).
  Future<Workspace> updateWorkspace({
    required String id,
    String? name,
    String? budgetAmount,
    int? renewalDay,
    String? alertLabel,
    bool setAlertLabel = false,
  });

  Future<void> deleteWorkspace(String id);

  Future<List<WorkspaceMember>> listMembers(String workspaceId);

  Future<List<Staple>> listStaples(String workspaceId);

  Future<Staple> createStaple({
    required String workspaceId,
    required String name,
    required String defaultQty,
    String? notes,
  });

  Future<Staple> updateStaple({
    required String workspaceId,
    required String stapleId,
    required String name,
    required String defaultQty,
    String? notes,
  });

  Future<void> deleteStaple({
    required String workspaceId,
    required String stapleId,
  });

  Future<({String billingCycle, List<ShopOrder> items})> listOrders({
    required String workspaceId,
    required String billingCycle,
  });

  Future<List<ShopOrder>> listPending();

  Future<ShopOrder> createOrder({
    required String workspaceId,
    required String name,
    required String billingCycle,
  });

  Future<ShopOrder> updateOrder({
    required String workspaceId,
    required String orderId,
    required String name,
  });

  Future<PurchaseResult> purchase({
    required String workspaceId,
    required String orderId,
    required String quantity,
    required String price,
  });

  Future<void> deleteOrder({
    required String workspaceId,
    required String orderId,
  });

  Future<void> notifyShopping(String workspaceId);
}
