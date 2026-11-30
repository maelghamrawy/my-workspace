import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/app_exception.dart';
import '../../../core/network/app_exception_l10n.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/primary_button.dart';
import '../../auth/presentation/widgets/form_error_banner.dart';
import '../domain/decimals.dart';
import '../domain/shop_order.dart';
import '../domain/workspace.dart';
import 'shopping_controller.dart';

Future<void> showOrderSheet(
  BuildContext context, {
  required Workspace workspace,
  required String billingCycle,
  ShopOrder? existing,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => OrderSheet(
      workspace: workspace,
      billingCycle: billingCycle,
      existing: existing,
    ),
  );
}

Future<void> showStapleSheet(
  BuildContext context, {
  required Workspace workspace,
  Staple? existing,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => StapleSheet(workspace: workspace, existing: existing),
  );
}

Future<void> showPurchaseSheet(
  BuildContext context, {
  required ShopOrder order,
  required Workspace workspace,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => PurchaseSheet(order: order, workspace: workspace),
  );
}

class OrderSheet extends ConsumerStatefulWidget {
  const OrderSheet({
    required this.workspace,
    required this.billingCycle,
    this.existing,
    super.key,
  });

  final Workspace workspace;
  final String billingCycle;
  final ShopOrder? existing;

  @override
  ConsumerState<OrderSheet> createState() => _OrderSheetState();
}

class _OrderSheetState extends ConsumerState<OrderSheet> {
  late final TextEditingController _name;
  late final TextEditingController _qty;
  late final TextEditingController _notes;
  var _asStaple = false;
  var _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.existing?.name ?? '');
    _qty = TextEditingController(text: '1.000');
    _notes = TextEditingController();
  }

  @override
  void dispose() {
    _name.dispose();
    _qty.dispose();
    _notes.dispose();
    super.dispose();
  }

  bool get _editing => widget.existing != null;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final suggestions = ref
            .watch(shoppingControllerProvider)
            .details[widget.workspace.id]
            ?.staples ??
        const <Staple>[];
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
              _editing ? 'orderForm.editTitle'.tr() : 'orderForm.title'.tr(),
              style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            Text(
              'orderForm.workspace'.tr(namedArgs: {'name': widget.workspace.name}),
              style: text.bodyMedium?.copyWith(color: context.appColors.textMuted),
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              controller: _name,
              label: 'orderForm.name'.tr(),
              hint: 'orderForm.hint'.tr(),
            ),
            if (!_editing && suggestions.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Text('orderForm.suggestions'.tr(), style: text.titleSmall),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final staple in suggestions.take(6))
                    ActionChip(
                      label: Text(staple.name),
                      avatar: const Icon(Icons.add, size: 18),
                      onPressed: () => _name.text = staple.name,
                    ),
                ],
              ),
            ],
            if (!_editing && widget.workspace.isRecurring) ...[
              const SizedBox(height: AppSpacing.md),
              Text('orderForm.destination'.tr(), style: text.titleSmall),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text('orderForm.thisMonth'.tr()),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text('orderForm.staples'.tr()),
                  ),
                ],
                selected: {_asStaple},
                onSelectionChanged: (value) =>
                    setState(() => _asStaple = value.first),
              ),
              if (_asStaple)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text('orderForm.staplesBody'.tr()),
                ),
              if (_asStaple) ...[
                AppTextField(
                  controller: _qty,
                  label: 'stapleForm.qty'.tr(),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                ),
                const SizedBox(height: AppSpacing.sm),
                AppTextField(
                  controller: _notes,
                  label: 'stapleForm.notes'.tr(),
                ),
              ],
            ],
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              FormErrorBanner(message: _error!),
            ],
            const SizedBox(height: AppSpacing.md),
            PrimaryButton(
              label: _editing ? 'common.save'.tr() : 'orderForm.submit'.tr(),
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
    final name = _name.text.trim();
    if (name.isEmpty || name.length > 160) {
      setState(() => _error = 'orderForm.invalidName'.tr());
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final notifier = ref.read(shoppingControllerProvider.notifier);
      final existing = widget.existing;
      if (existing != null) {
        await notifier.updateOrder(
          workspaceId: widget.workspace.id,
          orderId: existing.id,
          name: name,
        );
      } else if (_asStaple) {
        if (Decimals.quantityToMilli(_qty.text) == null) {
          setState(() {
            _saving = false;
            _error = 'purchase.invalidQuantity'.tr();
          });
          return;
        }
        await notifier.createStaple(
          workspaceId: widget.workspace.id,
          name: name,
          defaultQty: Decimals.milliToQuantity(
            Decimals.quantityToMilli(_qty.text)!,
          ),
          notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        );
      } else {
        await notifier.createOrder(
          workspaceId: widget.workspace.id,
          name: name,
          billingCycle: widget.billingCycle,
        );
      }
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

class StapleSheet extends ConsumerStatefulWidget {
  const StapleSheet({required this.workspace, this.existing, super.key});

  final Workspace workspace;
  final Staple? existing;

  @override
  ConsumerState<StapleSheet> createState() => _StapleSheetState();
}

class _StapleSheetState extends ConsumerState<StapleSheet> {
  late final TextEditingController _name;
  late final TextEditingController _qty;
  late final TextEditingController _notes;
  var _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.existing?.name ?? '');
    _qty = TextEditingController(text: widget.existing?.defaultQty ?? '1.000');
    _notes = TextEditingController(text: widget.existing?.notes ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _qty.dispose();
    _notes.dispose();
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
            widget.existing == null
                ? 'stapleForm.title'.tr()
                : 'stapleForm.editTitle'.tr(),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: AppSpacing.md),
          AppTextField(controller: _name, label: 'orderForm.name'.tr()),
          const SizedBox(height: AppSpacing.sm),
          AppTextField(
            controller: _qty,
            label: 'stapleForm.qty'.tr(),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          const SizedBox(height: AppSpacing.sm),
          AppTextField(controller: _notes, label: 'stapleForm.notes'.tr()),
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
    );
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    final milli = Decimals.quantityToMilli(_qty.text);
    if (name.isEmpty || milli == null || milli <= 0) {
      setState(() => _error = 'stapleForm.invalid'.tr());
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final notifier = ref.read(shoppingControllerProvider.notifier);
      final existing = widget.existing;
      final qty = Decimals.milliToQuantity(milli);
      final notes = _notes.text.trim().isEmpty ? null : _notes.text.trim();
      if (existing == null) {
        await notifier.createStaple(
          workspaceId: widget.workspace.id,
          name: name,
          defaultQty: qty,
          notes: notes,
        );
      } else {
        await notifier.updateStaple(
          workspaceId: widget.workspace.id,
          stapleId: existing.id,
          name: name,
          defaultQty: qty,
          notes: notes,
        );
      }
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

class PurchaseSheet extends ConsumerStatefulWidget {
  const PurchaseSheet({required this.order, required this.workspace, super.key});

  final ShopOrder order;
  final Workspace workspace;

  @override
  ConsumerState<PurchaseSheet> createState() => _PurchaseSheetState();
}

class _PurchaseSheetState extends ConsumerState<PurchaseSheet> {
  final _qty = TextEditingController(text: '1');
  final _price = TextEditingController();
  var _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _qty.addListener(_rebuild);
    _price.addListener(_rebuild);
  }

  @override
  void dispose() {
    _qty.removeListener(_rebuild);
    _price.removeListener(_rebuild);
    _qty.dispose();
    _price.dispose();
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final amounts = PurchaseAmounts.tryParse(_qty.text, _price.text);
    final line = amounts == null
        ? null
        : Decimals.lineTotalCents(amounts.quantity, amounts.price);
    final remaining = Decimals.moneyToCents(widget.workspace.remainingBudget);
    final preview = line == null || remaining == null
        ? null
        : Decimals.formatGrouped(Decimals.centsToMoney(remaining - line));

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
              'purchase.title'.tr(),
              style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            Text('purchase.subtitle'.tr(), style: text.bodyMedium),
            const SizedBox(height: AppSpacing.md),
            Text(widget.order.name, style: text.titleLarge),
            Text(
              'purchase.workspace'.tr(
                namedArgs: {'name': widget.workspace.name},
              ),
              style: text.bodyMedium?.copyWith(color: context.appColors.textMuted),
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              controller: _qty,
              label: 'purchase.quantity'.tr(),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onSubmitted: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppTextField(
              controller: _price,
              label: 'purchase.price'.tr(),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onSubmitted: (_) => setState(() {}),
            ),
            if (preview != null) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                'purchase.remaining'.tr(namedArgs: {'amount': preview}),
                style: text.titleMedium,
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              FormErrorBanner(message: _error!),
            ],
            const SizedBox(height: AppSpacing.md),
            PrimaryButton(
              label: 'purchase.submit'.tr(),
              loading: _saving,
              onPressed: _submit,
            ),
            TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context),
              child: Text('purchase.cancel'.tr()),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final amounts = PurchaseAmounts.tryParse(_qty.text, _price.text);
    if (amounts == null) {
      final qtyOk = Decimals.quantityToMilli(_qty.text.trim());
      setState(() {
        _error = qtyOk == null || qtyOk <= 0
            ? 'purchase.invalidQuantity'.tr()
            : 'purchase.invalidPrice'.tr();
      });
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(shoppingControllerProvider.notifier).purchase(
            workspaceId: widget.workspace.id,
            orderId: widget.order.id,
            quantity: amounts.quantity,
            price: amounts.price,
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
