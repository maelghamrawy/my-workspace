import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../../core/widgets/empty_state.dart';
import '../../auth/presentation/providers/auth_controller.dart';

/// Workspaces tab. Greeting shell only; the list arrives in a later ticket.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(authControllerProvider).user?.displayName ?? '';
    final text = Theme.of(context).textTheme;
    final greeting = name.isEmpty
        ? 'home.greetingNoName'.tr()
        : 'home.greeting'.tr(namedArgs: {'name': name});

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
            padding: const EdgeInsets.all(AppSpacing.lg),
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
                  'home.subtitle'.tr(),
                  style: text.bodyLarge?.copyWith(
                    color: context.appColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: EmptyState(
              icon: Icons.grid_view_rounded,
              title: 'home.emptyTitle'.tr(),
              body: 'home.emptyBody'.tr(),
            ),
          ),
        ],
      ),
    );
  }
}
