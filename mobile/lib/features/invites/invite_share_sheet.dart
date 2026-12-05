import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/app_exception.dart';
import '../../core/network/app_exception_l10n.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/primary_button.dart';
import '../shopping/domain/workspace.dart';
import '../shopping/presentation/shopping_controller.dart';
import 'invite_share.dart';

/// Bottom sheet: invite code + WhatsApp / system share / copy / rotate.
Future<void> showInviteShareSheet(
  BuildContext context, {
  required Workspace workspace,
  InviteShare? share,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => InviteShareSheet(
      workspace: workspace,
      share: share ?? InviteShare(),
    ),
  );
}

class InviteShareSheet extends ConsumerStatefulWidget {
  const InviteShareSheet({
    required this.workspace,
    required this.share,
    this.onSkip,
    this.titleKey = 'workspace.inviteTitle',
    this.showSkip = false,
    super.key,
  });

  final Workspace workspace;
  final InviteShare share;
  final VoidCallback? onSkip;
  final String titleKey;
  final bool showSkip;

  @override
  ConsumerState<InviteShareSheet> createState() => _InviteShareSheetState();
}

class _InviteShareSheetState extends ConsumerState<InviteShareSheet> {
  late Workspace _workspace;
  var _rotating = false;

  @override
  void initState() {
    super.initState();
    _workspace = widget.workspace;
  }

  static void _maybePop(BuildContext context) {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final languageCode = context.locale.languageCode;
    final text = Theme.of(context).textTheme;
    final canRotate = _workspace.inviteToken != null &&
        _workspace.inviteToken!.isNotEmpty;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.titleKey.tr(),
              style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'workspace.inviteBody'.tr(
                namedArgs: {'name': _workspace.name},
              ),
              style: text.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.md),
            Text('workspace.inviteCode'.tr(), style: text.titleSmall),
            const SizedBox(height: AppSpacing.xs),
            SelectableText(
              _workspace.inviteCode,
              style: text.headlineMedium,
            ),
            const SizedBox(height: AppSpacing.md),
            PrimaryButton(
              label: 'workspace.shareWhatsApp'.tr(),
              icon: Icons.chat_outlined,
              onPressed: () async {
                await widget.share.shareWhatsApp(_workspace, languageCode);
                if (context.mounted) _maybePop(context);
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton.icon(
              onPressed: () async {
                await widget.share.shareSystem(_workspace, languageCode);
                if (context.mounted) _maybePop(context);
              },
              icon: const Icon(Icons.ios_share_outlined),
              label: Text('workspace.shareOther'.tr()),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(text: _workspace.inviteCode),
                );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('workspace.copied'.tr())),
                  );
                }
              },
              icon: const Icon(Icons.copy),
              label: Text('workspace.copy'.tr()),
            ),
            if (canRotate) ...[
              const SizedBox(height: AppSpacing.sm),
              TextButton.icon(
                onPressed: _rotating ? null : () => _confirmRotate(context),
                icon: _rotating
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.link_off_outlined),
                label: Text('workspace.resetInviteLink'.tr()),
              ),
            ],
            if (widget.showSkip) ...[
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: AlignmentDirectional.center,
                child: TextButton(
                  onPressed: () {
                    _maybePop(context);
                    widget.onSkip?.call();
                  },
                  child: Text('common.skip'.tr()),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmRotate(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('workspace.resetInviteTitle'.tr()),
        content: Text('workspace.resetInviteBody'.tr()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('common.cancel'.tr()),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('workspace.resetInviteConfirm'.tr()),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    setState(() => _rotating = true);
    try {
      final updated = await ref
          .read(shoppingControllerProvider.notifier)
          .rotateInviteToken(_workspace.id);
      if (!mounted) return;
      setState(() {
        _workspace = updated;
        _rotating = false;
      });
      final messenger = ScaffoldMessenger.of(this.context);
      messenger.showSnackBar(
        SnackBar(content: Text('workspace.resetInviteDone'.tr())),
      );
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() => _rotating = false);
      final messenger = ScaffoldMessenger.of(this.context);
      messenger.showSnackBar(
        SnackBar(content: Text(error.userMessage)),
      );
    }
  }
}

/// Skippable post-create "Invite someone" step for the first workspace.
Future<void> showInviteOnboardingSheet(
  BuildContext context, {
  required Workspace workspace,
  InviteShare? share,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isDismissible: true,
    enableDrag: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => InviteShareSheet(
      workspace: workspace,
      share: share ?? InviteShare(),
      titleKey: 'inviteOnboarding.title',
      showSkip: true,
    ),
  );
}
