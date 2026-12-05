import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/app_exception_l10n.dart';
import '../../../core/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/primary_button.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../shopping/domain/decimals.dart';
import '../../shopping/domain/workspace.dart';
import '../../invites/invite_share_sheet.dart';
import '../../shopping/presentation/shopping_controller.dart';
import '../../shopping/presentation/shopping_state.dart';
import 'workspace_sheets.dart';

/// Workspaces home: recurring and active one-time cards, create, and join.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  @override
  void initState() {
    super.initState();
    Future<void>.microtask(
      () => ref.read(shoppingControllerProvider.notifier).ensureHome(),
    );
  }

  Future<void> _createWorkspace(BuildContext context) async {
    final wasEmpty = ref.read(shoppingControllerProvider).home.isEmpty;
    final created = await showCreateWorkspaceSheet(context);
    if (!context.mounted || created == null) return;
    if (wasEmpty) {
      await showInviteOnboardingSheet(context, workspace: created);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = ref.watch(authControllerProvider).user?.displayName ?? '';
    final shopping = ref.watch(shoppingControllerProvider);
    final text = Theme.of(context).textTheme;
    final greeting = name.isEmpty
        ? 'home.greetingNoName'.tr()
        : 'home.greeting'.tr(namedArgs: {'name': name});
    final pending = shopping.pendingTotal;
    final subtitle = pending > 0
        ? 'home.pendingToday'.tr(namedArgs: {'count': '$pending'})
        : 'home.subtitle'.tr();

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              0,
            ),
            child: BrandLogo(),
          ),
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
                  greeting,
                  style: text.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  subtitle,
                  style: text.bodyLarge?.copyWith(
                    color: context.appColors.textMuted,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                PrimaryButton(
                  label: 'home.newWorkspace'.tr(),
                  icon: Icons.add,
                  onPressed: () => _createWorkspace(context),
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: () => showJoinWorkspaceSheet(context),
                    child: Text('home.join'.tr()),
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _HomeBody(shopping: shopping)),
        ],
      ),
    );
  }
}

class _HomeBody extends StatelessWidget {
  const _HomeBody({required this.shopping});

  final ShoppingState shopping;

  @override
  Widget build(BuildContext context) {
    if (shopping.homeLoading && shopping.home.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (shopping.homeError != null && shopping.home.isEmpty) {
      return EmptyState(
        icon: Icons.cloud_off_outlined,
        title: 'home.emptyTitle'.tr(),
        body: shopping.homeError!.userMessage,
      );
    }
    if (shopping.home.isEmpty) {
      return EmptyState(
        icon: Icons.grid_view_rounded,
        title: 'home.emptyTitle'.tr(),
        body: 'home.emptyBody'.tr(),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      itemCount: shopping.home.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, index) {
        return WorkspaceCard(workspace: shopping.home[index]);
      },
    );
  }
}

class WorkspaceCard extends ConsumerWidget {
  const WorkspaceCard({required this.workspace, super.key});

  final Workspace workspace;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final caption = workspace.isRecurring
        ? 'home.renewsOn'.tr(namedArgs: {'day': '${workspace.renewalDay ?? 1}'})
        : 'home.thisMonthOnly'.tr();
    final remaining = Decimals.formatGrouped(workspace.remainingBudget);
    final budget = Decimals.formatGrouped(workspace.budgetAmount);

    return AppCard(
      onTap: () => context.push(AppRoutes.workspace(workspace.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _KindIcon(recurring: workspace.isRecurring),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      workspace.name,
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      caption,
                      style: text.bodySmall?.copyWith(
                        color: context.appColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert),
                onSelected: (value) {
                  if (value == 'edit') {
                    showEditWorkspaceSheet(context, workspace);
                  } else if (value == 'delete') {
                    _confirmDelete(context, ref);
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'edit',
                    child: Text('workspace.edit'.tr()),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text('workspace.delete'.tr()),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'home.pendingCount'.tr(
              namedArgs: {'count': '${workspace.pendingCount}'},
            ),
            style: text.labelLarge,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'home.budgetUsed'.tr(),
            style: text.bodySmall?.copyWith(color: context.appColors.textMuted),
          ),
          const SizedBox(height: AppSpacing.xs),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.compact),
            child: LinearProgressIndicator(
              value: workspace.spentFraction,
              minHeight: 8,
              backgroundColor: scheme.surfaceContainerHigh,
              color: scheme.primary,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'home.remainingOf'.tr(
              namedArgs: {'remaining': remaining, 'budget': budget},
            ),
            style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('workspace.deleteTitle'.tr()),
        content: Text(
          'workspace.deleteBody'.tr(namedArgs: {'name': workspace.name}),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('common.cancel'.tr()),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('workspace.delete'.tr()),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await ref
        .read(shoppingControllerProvider.notifier)
        .deleteWorkspace(workspace.id);
  }
}

class _KindIcon extends StatelessWidget {
  const _KindIcon({required this.recurring});

  final bool recurring;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadius.compact),
      ),
      child: Icon(
        recurring ? Icons.event_repeat : Icons.beach_access_outlined,
        color: scheme.primary,
      ),
    );
  }
}
