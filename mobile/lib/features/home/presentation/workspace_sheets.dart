import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/app_exception.dart';
import '../../../core/network/app_exception_l10n.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/primary_button.dart';
import '../../auth/presentation/widgets/form_error_banner.dart';
import '../../shopping/domain/billing_cycle.dart';
import '../../shopping/domain/workspace.dart';
import '../../shopping/presentation/shopping_controller.dart';

Future<Workspace?> showCreateWorkspaceSheet(BuildContext context) {
  return showModalBottomSheet<Workspace>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => const CreateWorkspaceSheet(),
  );
}

Future<void> showJoinWorkspaceSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => const JoinWorkspaceSheet(),
  );
}

Future<void> showEditWorkspaceSheet(BuildContext context, Workspace workspace) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => EditWorkspaceSheet(workspace: workspace),
  );
}

class CreateWorkspaceSheet extends ConsumerStatefulWidget {
  const CreateWorkspaceSheet({super.key});

  @override
  ConsumerState<CreateWorkspaceSheet> createState() =>
      _CreateWorkspaceSheetState();
}

class _CreateWorkspaceSheetState extends ConsumerState<CreateWorkspaceSheet> {
  final _name = TextEditingController();
  final _budget = TextEditingController();
  final _alert = TextEditingController();
  var _recurring = true;
  var _day = 1;
  var _saving = false;
  String? _error;

  static const _quickDays = [1, 5, 15, 25, 28];

  @override
  void dispose() {
    _name.dispose();
    _budget.dispose();
    _alert.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg + bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'createWorkspace.title'.tr(),
              style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text('createWorkspace.subtitle'.tr(), style: text.bodyMedium),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              controller: _name,
              label: 'createWorkspace.name'.tr(),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: AppSpacing.sm),
            AppTextField(
              controller: _budget,
              label: 'createWorkspace.budget'.tr(),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppTextField(
              controller: _alert,
              label: 'createWorkspace.alertLabel'.tr(),
              hint: 'createWorkspace.alertHint'.tr(),
              maxLength: WorkspaceDraft.maxAlertLabelLength,
              textInputAction: TextInputAction.done,
            ),
            const SizedBox(height: AppSpacing.md),
            Text('createWorkspace.renewal'.tr(), style: text.titleSmall),
            const SizedBox(height: AppSpacing.sm),
            _TypeOption(
              selected: _recurring,
              title: 'createWorkspace.monthly'.tr(),
              body: 'createWorkspace.monthlyBody'.tr(),
              onTap: () => setState(() => _recurring = true),
            ),
            const SizedBox(height: AppSpacing.sm),
            _TypeOption(
              selected: !_recurring,
              title: 'createWorkspace.oneTime'.tr(),
              body: 'createWorkspace.oneTimeBody'.tr(),
              onTap: () => setState(() => _recurring = false),
            ),
            if (_recurring) ...[
              const SizedBox(height: AppSpacing.md),
              Text('createWorkspace.renewalDay'.tr(), style: text.titleSmall),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  for (final day in _quickDays)
                    ChoiceChip(
                      label: Text(
                        day == 28
                            ? 'createWorkspace.dayPay'.tr()
                            : '$day',
                      ),
                      selected: _day == day,
                      onSelected: (_) => setState(() => _day = day),
                    ),
                ],
              ),
              Slider(
                value: _day.toDouble(),
                min: 1,
                max: 31,
                divisions: 30,
                label: '$_day',
                onChanged: (value) => setState(() => _day = value.round()),
              ),
              Text(
                'createWorkspace.dayOfMonth'.tr(namedArgs: {'day': '$_day'}),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              FormErrorBanner(message: _error!),
            ],
            const SizedBox(height: AppSpacing.md),
            PrimaryButton(
              label: 'createWorkspace.submit'.tr(),
              loading: _saving,
              onPressed: _submit,
            ),
            TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context),
              child: Text('common.cancel'.tr()),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final draft = _recurring
        ? WorkspaceDraft.recurring(
            name: _name.text,
            renewalDay: _day,
            budgetAmount: _budget.text,
            alertLabel: _alert.text,
          )
        : WorkspaceDraft.oneTime(
            name: _name.text,
            activeMonth: BillingCycle.fromDate(DateTime.now()),
            budgetAmount: _budget.text,
            alertLabel: _alert.text,
          );
    if (!draft.isValid) {
      setState(() => _error = 'createWorkspace.invalid'.tr());
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final created =
          await ref.read(shoppingControllerProvider.notifier).createWorkspace(draft);
      if (mounted) Navigator.pop(context, created);
    } on AppException catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.userMessage;
        });
      }
    }
  }
}

class JoinWorkspaceSheet extends ConsumerStatefulWidget {
  const JoinWorkspaceSheet({super.key});

  @override
  ConsumerState<JoinWorkspaceSheet> createState() => _JoinWorkspaceSheetState();
}

class _JoinWorkspaceSheetState extends ConsumerState<JoinWorkspaceSheet> {
  final _code = TextEditingController();
  var _saving = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg + bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'joinWorkspace.title'.tr(),
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: AppSpacing.sm),
          AppTextField(
            controller: _code,
            label: 'joinWorkspace.code'.tr(),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.md),
            FormErrorBanner(message: _error!),
          ],
          const SizedBox(height: AppSpacing.md),
          PrimaryButton(
            label: 'joinWorkspace.submit'.tr(),
            loading: _saving,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    if (_code.text.trim().isEmpty) {
      setState(() => _error = 'auth.required'.tr());
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(shoppingControllerProvider.notifier)
          .joinWorkspace(_code.text);
      if (mounted) Navigator.pop(context);
    } on AppException catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.userMessage;
        });
      }
    }
  }
}

class EditWorkspaceSheet extends ConsumerStatefulWidget {
  const EditWorkspaceSheet({required this.workspace, super.key});

  final Workspace workspace;

  @override
  ConsumerState<EditWorkspaceSheet> createState() => _EditWorkspaceSheetState();
}

class _EditWorkspaceSheetState extends ConsumerState<EditWorkspaceSheet> {
  late final TextEditingController _name;
  late final TextEditingController _budget;
  late final TextEditingController _alert;
  late int _day;
  var _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.workspace.name);
    _budget = TextEditingController(text: widget.workspace.budgetAmount);
    _alert = TextEditingController(text: widget.workspace.alertLabel ?? '');
    _day = widget.workspace.renewalDay ?? 1;
  }

  @override
  void dispose() {
    _name.dispose();
    _budget.dispose();
    _alert.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg + bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'workspace.edit'.tr(),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(controller: _name, label: 'createWorkspace.name'.tr()),
            const SizedBox(height: AppSpacing.sm),
            AppTextField(
              controller: _budget,
              label: 'createWorkspace.budget'.tr(),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppTextField(
              controller: _alert,
              label: 'createWorkspace.alertLabel'.tr(),
              hint: 'createWorkspace.alertHint'.tr(),
              maxLength: WorkspaceDraft.maxAlertLabelLength,
            ),
            if (widget.workspace.isRecurring) ...[
              const SizedBox(height: AppSpacing.sm),
              Text('createWorkspace.renewalDay'.tr()),
              Slider(
                value: _day.toDouble(),
                min: 1,
                max: 31,
                divisions: 30,
                label: '$_day',
                onChanged: (value) => setState(() => _day = value.round()),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              FormErrorBanner(message: _error!),
            ],
            const SizedBox(height: AppSpacing.md),
            PrimaryButton(
              label: 'common.save'.tr(),
              loading: _saving,
              onPressed: _submit,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final draft = widget.workspace.isRecurring
        ? WorkspaceDraft.recurring(
            name: _name.text,
            renewalDay: _day,
            budgetAmount: _budget.text,
            alertLabel: _alert.text,
          )
        : WorkspaceDraft.oneTime(
            name: _name.text,
            activeMonth: widget.workspace.activeMonth ??
                BillingCycle.fromDate(DateTime.now()),
            budgetAmount: _budget.text,
            alertLabel: _alert.text,
          );
    if (!draft.isValid) {
      setState(() => _error = 'createWorkspace.invalid'.tr());
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(shoppingControllerProvider.notifier).updateWorkspace(
            id: widget.workspace.id,
            name: _name.text.trim(),
            budgetAmount: _budget.text.trim().isEmpty ? '0.00' : _budget.text.trim(),
            renewalDay: widget.workspace.isRecurring ? _day : null,
            alertLabel: draft.normalizedAlertLabel,
            setAlertLabel: true,
          );
      if (mounted) Navigator.pop(context);
    } on AppException catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.userMessage;
        });
      }
    }
  }
}

class _TypeOption extends StatelessWidget {
  const _TypeOption({
    required this.selected,
    required this.title,
    required this.body,
    required this.onTap,
  });

  final bool selected;
  final String title;
  final String body;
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
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                color: scheme.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleSmall),
                    Text(body, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
