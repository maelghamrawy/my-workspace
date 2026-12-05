import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/app_exception_l10n.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../auth/presentation/widgets/form_error_banner.dart';
import '../../shopping/domain/decimals.dart';
import '../domain/report_models.dart';
import 'reports_controller.dart';
import 'reports_state.dart';
import 'summary_image_renderer.dart';

/// Monthly spend and product consumption, including ended one-time spaces.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  @override
  void initState() {
    super.initState();
    Future<void>.microtask(
      () => ref.read(reportsControllerProvider.notifier).load(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(reportsControllerProvider);
    final notifier = ref.read(reportsControllerProvider.notifier);
    final text = Theme.of(context).textTheme;
    final arabic = context.locale.languageCode == 'ar';
    final month = formatBillingMonth(state.cycle, arabic: arabic);
    final isCurrent = state.cycle == notifier.currentCycle;

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.md,
          AppSpacing.lg,
          AppSpacing.xl,
        ),
        children: [
          Text(
            'reports.title'.tr(),
            style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: AppSpacing.md),
          _MonthStepper(
            label: month,
            cycle: state.cycle,
            isCurrent: isCurrent,
            canAdvance: notifier.canAdvance,
            onPrevious: () => notifier.shift(-1),
            onNext: () => notifier.shift(1),
          ),
          const SizedBox(height: AppSpacing.md),
          SegmentedButton<ReportPane>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: ReportPane.workspaces,
                label: Text('reports.workspaces'.tr()),
                icon: const Icon(Icons.layers_outlined),
              ),
              ButtonSegment(
                value: ReportPane.consumption,
                label: Text('reports.consumption'.tr()),
                icon: const Icon(Icons.pie_chart_outline),
              ),
            ],
            selected: {state.pane},
            onSelectionChanged: (selection) => notifier.show(selection.first),
          ),
          const SizedBox(height: AppSpacing.md),
          if (state.exportError != null) ...[
            FormErrorBanner(message: state.exportError!.userMessage),
            const SizedBox(height: AppSpacing.md),
          ],
          if (state.loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (state.error != null) ...[
            FormErrorBanner(message: state.error!.userMessage),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => notifier.load(),
                child: Text('common.retry'.tr()),
              ),
            ),
          ] else ...[
            if (state.pane == ReportPane.workspaces)
              _WorkspacesPane(state: state, month: month)
            else
              _ConsumptionPane(state: state),
            const SizedBox(height: AppSpacing.lg),
            _ShareSummaryBar(state: state),
            const SizedBox(height: AppSpacing.md),
            _ExportBar(state: state),
          ],
        ],
      ),
    );
  }
}

class _MonthStepper extends StatelessWidget {
  const _MonthStepper({
    required this.label,
    required this.cycle,
    required this.isCurrent,
    required this.canAdvance,
    required this.onPrevious,
    required this.onNext,
  });

  final String label;
  final String cycle;
  final bool isCurrent;
  final bool canAdvance;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return AppCard(
      radius: AppRadius.compact,
      child: Row(
        children: [
          IconButton(
            tooltip: 'reports.previousMonth'.tr(),
            onPressed: onPrevious,
            icon: Icon(
              Directionality.of(context) == TextDirection.rtl
                  ? Icons.chevron_right
                  : Icons.chevron_left,
            ),
          ),
          Expanded(
            child: Column(
              children: [
                Icon(Icons.calendar_today_outlined, color: scheme.primary, size: 18),
                const SizedBox(height: AppSpacing.xs),
                Semantics(
                  label: cycle,
                  child: Text(
                    label,
                    style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                    textAlign: TextAlign.center,
                  ),
                ),
                if (isCurrent)
                  Text(
                    'reports.current'.tr(),
                    style: text.labelSmall?.copyWith(color: scheme.primary),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'reports.nextMonth'.tr(),
            onPressed: canAdvance ? onNext : null,
            icon: Icon(
              Directionality.of(context) == TextDirection.rtl
                  ? Icons.chevron_left
                  : Icons.chevron_right,
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkspacesPane extends StatelessWidget {
  const _WorkspacesPane({required this.state, required this.month});

  final ReportsState state;
  final String month;

  @override
  Widget build(BuildContext context) {
    final summary = state.summary;
    final rows = summary?.rows ?? const <ReportCycleRow>[];
    final totals = MonthTotals.of(rows);
    final text = Theme.of(context).textTheme;
    final muted = context.appColors.textMuted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('reports.totalSpend'.tr(), style: text.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'reports.acrossSpaces'.tr(namedArgs: {'month': month}),
                style: text.bodySmall?.copyWith(color: muted),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                Decimals.formatGrouped(Decimals.centsToMoney(totals.spentCents)),
                style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: AppSpacing.sm),
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.compact),
                child: LinearProgressIndicator(value: totals.spentFraction),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'reports.spentOfBudget'.tr(
                  namedArgs: {
                    'percent': '${totals.spentPercent}',
                    'budget': Decimals.formatGrouped(
                      Decimals.centsToMoney(totals.budgetCents),
                    ),
                  },
                ),
                style: text.bodySmall?.copyWith(color: muted),
              ),
              Text(
                'reports.remaining'.tr(
                  namedArgs: {
                    'amount': Decimals.formatGrouped(
                      Decimals.centsToMoney(totals.remainingCents),
                    ),
                  },
                ),
                style: text.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(
          'reports.spacesInMonth'.tr(namedArgs: {'month': month}),
          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'reports.spaceCount'.tr(namedArgs: {'count': '${rows.length}'}),
          style: text.bodySmall?.copyWith(color: muted),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (rows.isEmpty)
          const _PaneEmpty()
        else
          for (final row in rows) ...[
            _WorkspaceSpendCard(row: row),
            const SizedBox(height: AppSpacing.sm),
          ],
      ],
    );
  }
}

class _WorkspaceSpendCard extends StatelessWidget {
  const _WorkspaceSpendCard({required this.row});

  final ReportCycleRow row;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final muted = context.appColors.textMuted;
    final budget = Decimals.moneyToCents(row.budgetAmount) ?? 0;
    final spent = Decimals.moneyToCents(row.spentAmount) ?? 0;
    final fraction = budget <= 0 || spent <= 0
        ? 0.0
        : (spent / budget).clamp(0.0, 1.0);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                row.isOneTime ? Icons.event_outlined : Icons.home_outlined,
                color: scheme.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  row.workspaceName,
                  style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                Decimals.formatGrouped(row.spentAmount),
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            row.isOneTime ? 'reports.oneTime'.tr() : 'reports.recurring'.tr(),
            style: text.labelMedium?.copyWith(color: scheme.primary),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'reports.ordersOfBudget'.tr(
              namedArgs: {
                'count': '${row.orderCount}',
                'budget': Decimals.formatGrouped(row.budgetAmount),
              },
            ),
            style: text.bodySmall?.copyWith(color: muted),
          ),
          const SizedBox(height: AppSpacing.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.compact),
            child: LinearProgressIndicator(value: fraction),
          ),
        ],
      ),
    );
  }
}

class _ConsumptionPane extends StatelessWidget {
  const _ConsumptionPane({required this.state});

  final ReportsState state;

  @override
  Widget build(BuildContext context) {
    final items = state.consumption?.items ?? const <ConsumptionItem>[];
    final highlights = ConsumptionHighlights.of(items);
    final text = Theme.of(context).textTheme;
    final muted = context.appColors.textMuted;
    if (items.isEmpty) {
      return const _PaneEmpty();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (highlights.mostExpensive != null)
          _HighlightCard(
            label: 'reports.mostExpensive'.tr(),
            item: highlights.mostExpensive!,
            detail: Decimals.formatGrouped(highlights.mostExpensive!.spendTotal),
          ),
        if (highlights.mostFrequent != null) ...[
          const SizedBox(height: AppSpacing.sm),
          _HighlightCard(
            label: 'reports.mostFrequent'.tr(),
            item: highlights.mostFrequent!,
            detail: 'reports.purchaseCount'.tr(
              namedArgs: {'count': '${highlights.mostFrequent!.purchaseCount}'},
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        Text(
          'reports.consumptionLog'.tr(),
          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'reports.itemCount'.tr(namedArgs: {'count': '${items.length}'}),
          style: text.bodySmall?.copyWith(color: muted),
        ),
        const SizedBox(height: AppSpacing.sm),
        for (final item in items) ...[
          _ConsumptionCard(item: item),
          const SizedBox(height: AppSpacing.sm),
        ],
      ],
    );
  }
}

class _HighlightCard extends StatelessWidget {
  const _HighlightCard({
    required this.label,
    required this.item,
    required this.detail,
  });

  final String label;
  final ConsumptionItem item;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AppCard(
      radius: AppRadius.compact,
      child: Row(
        children: [
          const Icon(Icons.payments_outlined),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: text.labelMedium),
                Text(item.name, style: text.titleSmall),
              ],
            ),
          ),
          Text(detail, style: text.titleSmall),
        ],
      ),
    );
  }
}

class _ConsumptionCard extends StatelessWidget {
  const _ConsumptionCard({required this.item});

  final ConsumptionItem item;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.appColors.textMuted;
    return AppCard(
      child: Row(
        children: [
          const Icon(Icons.inventory_2_outlined),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.name, style: text.titleSmall),
                Text(
                  'reports.itemMeta'.tr(
                    namedArgs: {
                      'workspace': item.workspaceName,
                      'count': '${item.purchaseCount}',
                      'quantity': item.quantityTotal,
                    },
                  ),
                  style: text.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
          ),
          Text(
            Decimals.formatGrouped(item.spendTotal),
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _PaneEmpty extends StatelessWidget {
  const _PaneEmpty();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
      child: Column(
        children: [
          Icon(
            Icons.bar_chart_rounded,
            size: 40,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'reports.emptyMonth'.tr(),
            style: text.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'reports.emptyBody'.tr(),
            style: text.bodyMedium?.copyWith(color: context.appColors.textMuted),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _ShareSummaryBar extends ConsumerStatefulWidget {
  const _ShareSummaryBar({required this.state});

  final ReportsState state;

  @override
  ConsumerState<_ShareSummaryBar> createState() => _ShareSummaryBarState();
}

class _ShareSummaryBarState extends ConsumerState<_ShareSummaryBar> {
  bool _hideAmounts = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final busy =
        widget.state.exporting != null || widget.state.sharingSummary;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'reports.shareSummaryTitle'.tr(),
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'reports.shareSummaryBody'.tr(),
            style: text.bodySmall?.copyWith(color: context.appColors.textMuted),
          ),
          const SizedBox(height: AppSpacing.sm),
          SwitchListTile(
            key: const Key('hide-amounts'),
            contentPadding: EdgeInsets.zero,
            title: Text(
              'reports.hideAmounts'.tr(),
              style: text.bodyMedium,
            ),
            value: _hideAmounts,
            onChanged: busy
                ? null
                : (value) => setState(() => _hideAmounts = value),
          ),
          const SizedBox(height: AppSpacing.sm),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const Key('share-summary'),
              onPressed: busy
                  ? null
                  : () {
                      final arabic = context.locale.languageCode == 'ar';
                      final capture =
                          ref.read(summaryShareCaptureProvider) ??
                              ((snapshot) =>
                                  captureSummaryShareCard(context, snapshot));
                      ref.read(reportsControllerProvider.notifier).shareSummary(
                            hideAmounts: _hideAmounts,
                            arabic: arabic,
                            capture: capture,
                          );
                    },
              icon: widget.state.sharingSummary
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.ios_share_outlined),
              label: Text('reports.shareSummary'.tr()),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExportBar extends ConsumerWidget {
  const _ExportBar({required this.state});

  final ReportsState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final exporting = state.exporting;
    final busy = exporting != null || state.sharingSummary;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'reports.exportTitle'.tr(),
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'reports.exportBody'.tr(),
            style: text.bodySmall?.copyWith(color: context.appColors.textMuted),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const Key('export-pdf'),
                  onPressed: busy
                      ? null
                      : () => ref
                          .read(reportsControllerProvider.notifier)
                          .export(ReportExportKind.pdf),
                  child: exporting == ReportExportKind.pdf
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text('reports.exportPdf'.tr()),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: OutlinedButton(
                  key: const Key('export-xlsx'),
                  onPressed: busy
                      ? null
                      : () => ref
                          .read(reportsControllerProvider.notifier)
                          .export(ReportExportKind.xlsx),
                  child: exporting == ReportExportKind.xlsx
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text('reports.exportExcel'.tr()),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
