import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../shopping/domain/decimals.dart';
import '../domain/summary_share_snapshot.dart';

/// Branded monthly summary card for the system share sheet.
///
/// Fixed 400×500 logical size (4:5, story/square friendly). Always light-themed
/// when wrapped by [captureSummaryShareCard]; uses bundled IBM Plex fonts.
class SummaryShareCard extends StatelessWidget {
  const SummaryShareCard({super.key, required this.snapshot});

  static const Size logicalSize = Size(400, 560);

  final SummaryShareSnapshot snapshot;

  String get _fontFamily =>
      snapshot.arabic ? 'IBMPlexSansArabic' : 'IBMPlexSans';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = context.appColors.textMuted;
    final totals = snapshot.totals;

    TextStyle style(
      double size, {
      FontWeight weight = FontWeight.w400,
      Color? color,
    }) {
      return TextStyle(
        fontFamily: _fontFamily,
        fontSize: size,
        fontWeight: weight,
        color: color ?? scheme.onSurface,
        height: 1.2,
      );
    }

    return Directionality(
      textDirection: snapshot.arabic ? TextDirection.rtl : TextDirection.ltr,
      child: SizedBox(
        width: logicalSize.width,
        height: logicalSize.height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AppPalette.lightBackground,
                AppPalette.lightSurfaceContainerLow,
                AppPalette.lightSurfaceContainer.withValues(alpha: 0.85),
              ],
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 28, 28, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(AppRadius.compact),
                      ),
                      child: Icon(
                        Icons.kitchen_rounded,
                        color: scheme.onPrimary,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      'app.name'.tr(),
                      style: style(
                        22,
                        weight: FontWeight.w700,
                        color: scheme.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  snapshot.monthLabel,
                  style: style(14, color: muted),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'reports.shareCardHeadline'.tr(),
                  style: style(26, weight: FontWeight.w700),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'reports.totalSpend'.tr(),
                  style: style(13, color: muted),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  snapshot.hideAmounts
                      ? 'reports.shareCardSpentPercent'.tr(
                          namedArgs: {'percent': '${totals.spentPercent}'},
                        )
                      : Decimals.formatGrouped(
                          Decimals.centsToMoney(totals.spentCents),
                        ),
                  style: style(32, weight: FontWeight.w700),
                ),
                const SizedBox(height: AppSpacing.sm),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.compact),
                  child: LinearProgressIndicator(
                    value: totals.spentFraction,
                    minHeight: 8,
                    backgroundColor: scheme.surfaceContainerHighest,
                    color: AppPalette.brandAccent,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  snapshot.hideAmounts
                      ? 'reports.shareCardOfBudget'.tr(
                          namedArgs: {'percent': '${totals.spentPercent}'},
                        )
                      : 'reports.spentOfBudget'.tr(
                          namedArgs: {
                            'percent': '${totals.spentPercent}',
                            'budget': Decimals.formatGrouped(
                              Decimals.centsToMoney(totals.budgetCents),
                            ),
                          },
                        ),
                  style: style(12, color: muted),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'reports.shareCardByWorkspace'.tr(),
                  style: style(14, weight: FontWeight.w600),
                ),
                const SizedBox(height: AppSpacing.sm),
                if (snapshot.workspaces.isEmpty)
                  Text(
                    'reports.emptyMonth'.tr(),
                    style: style(13, color: muted),
                  )
                else
                  for (final slice in snapshot.workspaces.take(3)) ...[
                    _WorkspaceRow(
                      slice: slice,
                      hideAmounts: snapshot.hideAmounts,
                      style: style,
                      muted: muted,
                      primary: scheme.primary,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                if (snapshot.topItems.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'reports.shareCardTopItems'.tr(),
                    style: style(14, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  for (final item in snapshot.topItems) ...[
                    _TopItemRow(
                      item: item,
                      hideAmounts: snapshot.hideAmounts,
                      style: style,
                      muted: muted,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                  ],
                ],
                const Spacer(),
                Text(
                  'reports.shareCardFooter'.tr(),
                  style: style(11, color: muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkspaceRow extends StatelessWidget {
  const _WorkspaceRow({
    required this.slice,
    required this.hideAmounts,
    required this.style,
    required this.muted,
    required this.primary,
  });

  final SummaryWorkspaceSlice slice;
  final bool hideAmounts;
  final TextStyle Function(
    double size, {
    FontWeight weight,
    Color? color,
  }) style;
  final Color muted;
  final Color primary;

  @override
  Widget build(BuildContext context) {
    final value = hideAmounts
        ? 'reports.shareCardPercentOnly'.tr(
            namedArgs: {'percent': '${slice.percentOfTotal}'},
          )
        : Decimals.formatGrouped(Decimals.centsToMoney(slice.spentCents));
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: primary,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            slice.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style(13, weight: FontWeight.w500),
          ),
        ),
        Text(value, style: style(13, weight: FontWeight.w700)),
        if (!hideAmounts) ...[
          const SizedBox(width: AppSpacing.xs),
          Text(
            'reports.shareCardPercentOnly'.tr(
              namedArgs: {'percent': '${slice.percentOfTotal}'},
            ),
            style: style(11, color: muted),
          ),
        ],
      ],
    );
  }
}

class _TopItemRow extends StatelessWidget {
  const _TopItemRow({
    required this.item,
    required this.hideAmounts,
    required this.style,
    required this.muted,
  });

  final SummaryTopItem item;
  final bool hideAmounts;
  final TextStyle Function(
    double size, {
    FontWeight weight,
    Color? color,
  }) style;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final value = hideAmounts
        ? 'reports.shareCardPercentOnly'.tr(
            namedArgs: {'percent': '${item.percentOfTotal}'},
          )
        : Decimals.formatGrouped(Decimals.centsToMoney(item.spendCents));
    return Row(
      children: [
        Expanded(
          child: Text(
            item.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style(13),
          ),
        ),
        Text(value, style: style(13, weight: FontWeight.w600, color: muted)),
      ],
    );
  }
}
