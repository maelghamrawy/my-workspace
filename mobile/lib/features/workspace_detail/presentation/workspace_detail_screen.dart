import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/app_exception_l10n.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/primary_button.dart';
import '../../shopping/domain/billing_cycle.dart';
import '../../shopping/domain/decimals.dart';
import '../../shopping/domain/shop_order.dart';
import '../../shopping/domain/workspace.dart';
import '../../shopping/presentation/order_sheets.dart';
import '../../shopping/presentation/shopping_controller.dart';
import '../../shopping/presentation/shopping_state.dart';

class WorkspaceDetailScreen extends ConsumerStatefulWidget {
  const WorkspaceDetailScreen({required this.workspaceId, super.key});

  final String workspaceId;

  @override
  ConsumerState<WorkspaceDetailScreen> createState() =>
      _WorkspaceDetailScreenState();
}

class _WorkspaceDetailScreenState extends ConsumerState<WorkspaceDetailScreen> {
  var _showStaples = false;
  var _notifying = false;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(
      () => ref
          .read(shoppingControllerProvider.notifier)
          .openDetail(widget.workspaceId),
    );
  }

  @override
  Widget build(BuildContext context) {
    final slice = ref.watch(shoppingControllerProvider).details[widget.workspaceId];
    final workspace = slice?.workspace;
    return Scaffold(
      appBar: AppBar(
        title: Text(workspace?.name ?? 'workspace.details'.tr()),
        actions: [
          if (workspace != null)
            IconButton(
              tooltip: 'workspace.invite'.tr(),
              onPressed: () => _shareInvite(context, workspace),
              icon: const Icon(Icons.person_add_alt_1_outlined),
            ),
        ],
      ),
      floatingActionButton: workspace == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => showOrderSheet(
                context,
                workspace: workspace,
                billingCycle: slice?.cycle ?? workspace.billingCycle,
              ),
              icon: const Icon(Icons.add),
              label: Text('workspace.addOrder'.tr()),
            ),
      body: slice == null
          ? const Center(child: CircularProgressIndicator())
          : _DetailBody(
              slice: slice,
              showStaples: _showStaples && workspace!.isRecurring,
              onShowOrders: () => setState(() => _showStaples = false),
              onShowStaples: () => setState(() => _showStaples = true),
              onShiftMonth: (delta) {
                final next = BillingCycle.shift(slice.cycle, delta);
                ref
                    .read(shoppingControllerProvider.notifier)
                    .setCycle(widget.workspaceId, next);
              },
              notifying: _notifying,
              onNotify: () => _notify(workspace!),
            ),
    );
  }

  Future<void> _shareInvite(BuildContext context, Workspace workspace) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'workspace.inviteCode'.tr(),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: AppSpacing.sm),
            SelectableText(
              workspace.inviteCode,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: AppSpacing.md),
            PrimaryButton(
              label: 'workspace.copy'.tr(),
              icon: Icons.copy,
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(text: workspace.inviteCode),
                );
                if (context.mounted) {
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('workspace.copied'.tr())),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _notify(Workspace workspace) async {
    setState(() => _notifying = true);
    try {
      await ref
          .read(shoppingControllerProvider.notifier)
          .notifyShopping(workspace.id);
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
}

class _DetailBody extends ConsumerWidget {
  const _DetailBody({
    required this.slice,
    required this.showStaples,
    required this.onShowOrders,
    required this.onShowStaples,
    required this.onShiftMonth,
    required this.notifying,
    required this.onNotify,
  });

  final DetailSlice slice;
  final bool showStaples;
  final VoidCallback onShowOrders;
  final VoidCallback onShowStaples;
  final void Function(int delta) onShiftMonth;
  final bool notifying;
  final VoidCallback onNotify;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = slice.workspace;
    final text = Theme.of(context).textTheme;
    final cycleDate = BillingCycle.toDate(slice.cycle);
    final monthLabel = cycleDate == null
        ? slice.cycle
        : DateFormat.yMMMM(context.locale.toString()).format(cycleDate);
    final isCurrent = slice.cycle == workspace.billingCycle;
    final percent = isCurrent ? workspace.remainingPercent : null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        96,
      ),
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () => onShiftMonth(-1),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Column(
                children: [
                  Text(monthLabel, style: text.titleMedium),
                  if (isCurrent)
                    Text(
                      'workspace.current'.tr(),
                      style: text.labelMedium?.copyWith(
                        color: context.appColors.textMuted,
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              onPressed: () => onShiftMonth(1),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('workspace.monthBudget'.tr(), style: text.titleSmall),
              if (workspace.isRecurring && workspace.renewalDay != null)
                Text(
                  'home.renewsOn'.tr(
                    namedArgs: {'day': '${workspace.renewalDay}'},
                  ),
                  style: text.bodySmall?.copyWith(
                    color: context.appColors.textMuted,
                  ),
                ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                Decimals.formatGrouped(
                  isCurrent ? workspace.remainingBudget : _spent(slice),
                ),
                style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              Text(
                isCurrent
                    ? 'home.remainingOf'.tr(namedArgs: {
                        'remaining': Decimals.formatGrouped(
                          workspace.remainingBudget,
                        ),
                        'budget': Decimals.formatGrouped(workspace.budgetAmount),
                      })
                    : 'workspace.spentInMonth'.tr(),
                style: text.bodyMedium,
              ),
              if (percent != null)
                Text(
                  'workspace.remainingPercent'.tr(namedArgs: {'percent': '$percent'}),
                  style: text.labelLarge?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
            ],
          ),
        ),
        if (workspace.hasAlertLabel) ...[
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            onPressed: notifying ? null : onNotify,
            icon: notifying
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.notifications_active_outlined),
            label: Text(workspace.alertLabel!),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        if (workspace.isRecurring)
          Row(
            children: [
              Expanded(
                child: _SectionChip(
                  label: 'workspace.ordersTab'.tr(
                    namedArgs: {'count': '${slice.pendingOrders.length}'},
                  ),
                  selected: !showStaples,
                  onTap: onShowOrders,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _SectionChip(
                  label: 'workspace.staplesTab'.tr(
                    namedArgs: {'count': '${slice.staples.length}'},
                  ),
                  selected: showStaples,
                  onTap: onShowStaples,
                ),
              ),
            ],
          )
        else
          Text('workspace.oneTimeBanner'.tr(), style: text.bodyMedium),
        if (workspace.isRecurring && !showStaples)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Text('workspace.recurringBanner'.tr(), style: text.bodySmall),
          ),
        const SizedBox(height: AppSpacing.md),
        if (slice.error != null)
          Text(slice.error!.userMessage, style: text.bodyMedium),
        if (slice.loading) const LinearProgressIndicator(),
        if (showStaples)
          ..._staples(context, ref, workspace, slice)
        else ...[
          ..._orders(context, workspace, slice),
          const SizedBox(height: AppSpacing.md),
          ExpansionTile(
            title: Text('workspace.purchased'.tr()),
            subtitle: Text(
              'workspace.purchasedCount'.tr(
                namedArgs: {'count': '${slice.purchasedOrders.length}'},
              ),
            ),
            children: [
              for (final order in slice.purchasedOrders)
                _PurchasedTile(order: order, members: slice.memberNames),
              if (slice.purchasedOrders.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Text('workspace.purchasedEmpty'.tr()),
                ),
            ],
          ),
        ],
      ],
    );
  }

  List<Widget> _orders(
    BuildContext context,
    Workspace workspace,
    DetailSlice slice,
  ) {
    if (slice.pendingOrders.isEmpty) {
      return [
        EmptyState(
          icon: Icons.shopping_bag_outlined,
          title: 'workspace.ordersTab'.tr(namedArgs: {'count': '0'}),
          body: 'pending.emptyBody'.tr(),
        ),
      ];
    }
    return [
      for (final order in slice.pendingOrders)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: _PendingTile(
            order: order,
            members: slice.memberNames,
            onPurchase: () => showPurchaseSheet(
              context,
              order: order,
              workspace: workspace,
            ),
            onEdit: () => showOrderSheet(
              context,
              workspace: workspace,
              billingCycle: slice.cycle,
              existing: order,
            ),
          ),
        ),
    ];
  }

  List<Widget> _staples(
    BuildContext context,
    WidgetRef ref,
    Workspace workspace,
    DetailSlice slice,
  ) {
    return [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: () => showStapleSheet(context, workspace: workspace),
          icon: const Icon(Icons.add),
          label: Text('stapleForm.title'.tr()),
        ),
      ),
      for (final staple in slice.staples)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: AppCard(
            child: Row(
              children: [
                const Icon(Icons.inventory_2_outlined),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(staple.name),
                      Text(
                        staple.notes == null || staple.notes!.isEmpty
                            ? 'stapleForm.qtyLine'.tr(
                                namedArgs: {'qty': staple.defaultQty},
                              )
                            : '${staple.defaultQty} · ${staple.notes}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'workspace.edit'.tr(),
                  onPressed: () => showStapleSheet(
                    context,
                    workspace: workspace,
                    existing: staple,
                  ),
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: 'workspace.delete'.tr(),
                  onPressed: () => ref
                      .read(shoppingControllerProvider.notifier)
                      .deleteStaple(
                        workspaceId: workspace.id,
                        stapleId: staple.id,
                      ),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        ),
    ];
  }

  static String _spent(DetailSlice slice) {
    var cents = 0;
    for (final order in slice.purchasedOrders) {
      final line = Decimals.lineTotalCents(
        order.quantity ?? '',
        order.price ?? '',
      );
      if (line != null) cents += line;
    }
    return Decimals.centsToMoney(cents);
  }
}

class _SectionChip extends StatelessWidget {
  const _SectionChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.primaryContainer : scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Text(label, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}

class _PendingTile extends StatelessWidget {
  const _PendingTile({
    required this.order,
    required this.members,
    required this.onPurchase,
    required this.onEdit,
  });

  final ShopOrder order;
  final Map<String, String> members;
  final VoidCallback onPurchase;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final name = members[order.createdBy];
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.shopping_basket_outlined),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  order.name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'workspace.edit'.tr(),
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined),
              ),
            ],
          ),
          if (name != null && name.isNotEmpty)
            Text('workspace.requestedBy'.tr(namedArgs: {'name': name})),
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.tonalIcon(
              onPressed: onPurchase,
              icon: const Icon(Icons.check_circle_outline),
              label: Text('workspace.markPurchased'.tr()),
            ),
          ),
        ],
      ),
    );
  }
}

class _PurchasedTile extends StatelessWidget {
  const _PurchasedTile({required this.order, required this.members});

  final ShopOrder order;
  final Map<String, String> members;

  @override
  Widget build(BuildContext context) {
    final buyer = members[order.purchasedBy] ?? '';
    final qty = order.quantity ?? '—';
    final price = order.price == null
        ? '—'
        : Decimals.formatGrouped(order.price!);
    return ListTile(
      leading: const Icon(Icons.receipt_long_outlined),
      title: Text(order.name),
      subtitle: Text(
        buyer.isEmpty
            ? 'workspace.purchasedLine'.tr(
                namedArgs: {'qty': qty, 'price': price},
              )
            : 'workspace.purchasedLineBuyer'.tr(
                namedArgs: {'qty': qty, 'price': price, 'name': buyer},
              ),
      ),
    );
  }
}
