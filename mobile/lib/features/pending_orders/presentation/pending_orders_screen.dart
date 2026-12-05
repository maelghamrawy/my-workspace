import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/app_exception_l10n.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/primary_button.dart';
import '../../shopping/domain/shop_order.dart';
import '../../shopping/domain/workspace.dart';
import '../../shopping/presentation/order_sheets.dart';
import '../../shopping/presentation/shopping_controller.dart';

/// Unified pending list across every workspace the member belongs to.
class PendingOrdersScreen extends ConsumerStatefulWidget {
  const PendingOrdersScreen({super.key});

  @override
  ConsumerState<PendingOrdersScreen> createState() =>
      _PendingOrdersScreenState();
}

class _PendingOrdersScreenState extends ConsumerState<PendingOrdersScreen> {
  String? _workspaceId;
  var _notifying = false;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() {
      ref.read(shoppingControllerProvider.notifier).ensurePending();
      ref.read(shoppingControllerProvider.notifier).ensureHome();
    });
  }

  @override
  Widget build(BuildContext context) {
    final shopping = ref.watch(shoppingControllerProvider);
    final text = Theme.of(context).textTheme;
    final groups = <String, List<ShopOrder>>{};
    for (final order in shopping.pending) {
      groups.putIfAbsent(order.workspaceId, () => []).add(order);
    }
    final visible = _workspaceId == null
        ? shopping.pending
        : shopping.pending
            .where((order) => order.workspaceId == _workspaceId)
            .toList();

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'pending.title'.tr(),
                  style: text.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                if (_alertTargets(shopping.home, visible).isNotEmpty)
                  PrimaryButton(
                    label: _alertButtonLabel(shopping.home, visible),
                    icon: Icons.notifications_active_outlined,
                    loading: _notifying,
                    onPressed: () => _notify(
                      _alertTargets(shopping.home, visible),
                    ),
                  ),
              ],
            ),
          ),
          if (groups.length > 1)
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: AppSpacing.sm),
                    child: FilterChip(
                      label: Text(
                        'pending.all'.tr(
                          namedArgs: {'count': '${shopping.pending.length}'},
                        ),
                      ),
                      selected: _workspaceId == null,
                      onSelected: (_) => setState(() => _workspaceId = null),
                    ),
                  ),
                  for (final entry in groups.entries)
                    Padding(
                      padding:
                          const EdgeInsetsDirectional.only(end: AppSpacing.sm),
                      child: FilterChip(
                        label: Text(
                          '${_name(shopping.home, entry.key)} ${entry.value.length}',
                        ),
                        selected: _workspaceId == entry.key,
                        onSelected: (_) =>
                            setState(() => _workspaceId = entry.key),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: _body(context, shopping.home, visible, shopping.pendingLoading, shopping.pendingError?.userMessage),
          ),
        ],
      ),
    );
  }

  Widget _body(
    BuildContext context,
    List<Workspace> home,
    List<ShopOrder> visible,
    bool loading,
    String? error,
  ) {
    if (loading && visible.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (error != null && visible.isEmpty) {
      return EmptyState(
        icon: Icons.cloud_off_outlined,
        title: 'pending.title'.tr(),
        body: error,
      );
    }
    if (visible.isEmpty) {
      return EmptyState(
        icon: Icons.shopping_bag_outlined,
        title: 'pending.title'.tr(),
        body: 'pending.emptyBody'.tr(),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(AppSpacing.lg),
      itemCount: visible.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, index) {
        final order = visible[index];
        final workspace = home
            .where((item) => item.id == order.workspaceId)
            .firstOrNull;
        return AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.shopping_basket_outlined),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          order.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          order.workspaceName.isNotEmpty
                              ? order.workspaceName
                              : _name(home, order.workspaceId),
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: context.appColors.textMuted,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              FilledButton.tonalIcon(
                onPressed: workspace == null
                    ? null
                    : () => showPurchaseSheet(
                          context,
                          order: order,
                          workspace: workspace,
                        ),
                icon: const Icon(Icons.check),
                label: Text('workspace.markPurchased'.tr()),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _notify(Set<String> workspaceIds) async {
    setState(() => _notifying = true);
    try {
      final notifier = ref.read(shoppingControllerProvider.notifier);
      for (final id in workspaceIds) {
        await notifier.notifyShopping(id);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('workspace.notified'.tr())),
        );
      }
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('errors.server'.tr())),
        );
      }
    } finally {
      if (mounted) setState(() => _notifying = false);
    }
  }

  Set<String> _alertTargets(List<Workspace> home, List<ShopOrder> visible) {
    final ids = visible.map((order) => order.workspaceId).toSet();
    return {
      for (final workspace in home)
        if (ids.contains(workspace.id) && workspace.hasAlertLabel) workspace.id,
    };
  }

  String _alertButtonLabel(List<Workspace> home, List<ShopOrder> visible) {
    final labels = <String>{
      for (final workspace in home)
        if (_alertTargets(home, visible).contains(workspace.id))
          workspace.alertLabel!.trim(),
    };
    if (labels.length == 1) return labels.first;
    return 'workspace.sendAlert'.tr();
  }

  String _name(List<Workspace> home, String id) {
    for (final workspace in home) {
      if (workspace.id == id) return workspace.name;
    }
    return id;
  }
}
