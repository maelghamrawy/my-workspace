import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_spacing.dart';
import '../../core/widgets/primary_button.dart';
import '../shopping/domain/workspace.dart';
import 'invite_share.dart';

/// Bottom sheet: invite code + WhatsApp / system share / copy.
Future<void> showInviteShareSheet(
  BuildContext context, {
  required Workspace workspace,
  InviteShare? share,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => InviteShareSheet(
      workspace: workspace,
      share: share ?? InviteShare(),
    ),
  );
}

class InviteShareSheet extends StatelessWidget {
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

  static void _maybePop(BuildContext context) {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final languageCode = context.locale.languageCode;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titleKey.tr(),
            style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'workspace.inviteBody'.tr(
              namedArgs: {'name': workspace.name},
            ),
            style: text.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.md),
          Text('workspace.inviteCode'.tr(), style: text.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          SelectableText(
            workspace.inviteCode,
            style: text.headlineMedium,
          ),
          const SizedBox(height: AppSpacing.md),
          PrimaryButton(
            label: 'workspace.shareWhatsApp'.tr(),
            icon: Icons.chat_outlined,
            onPressed: () async {
              await share.shareWhatsApp(workspace, languageCode);
              if (context.mounted) _maybePop(context);
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            onPressed: () async {
              await share.shareSystem(workspace, languageCode);
              if (context.mounted) _maybePop(context);
            },
            icon: const Icon(Icons.ios_share_outlined),
            label: Text('workspace.shareOther'.tr()),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(text: workspace.inviteCode),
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
          if (showSkip) ...[
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.center,
              child: TextButton(
                onPressed: () {
                  _maybePop(context);
                  onSkip?.call();
                },
                child: Text('common.skip'.tr()),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
        ],
      ),
    );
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
    builder: (_) => InviteShareSheet(
      workspace: workspace,
      share: share ?? InviteShare(),
      titleKey: 'inviteOnboarding.title',
      showSkip: true,
    ),
  );
}
