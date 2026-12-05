import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_locales.dart';
import '../../../core/network/app_exception.dart';
import '../../../core/network/app_exception_l10n.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/theme_mode_provider.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../auth/presentation/widgets/form_error_banner.dart';
import 'notification_preferences_controller.dart';
import 'push_registrar.dart';

/// Profile, language, theme, push registration, and sign-out. No avatars.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  PushRegistrationStatus _push = PushRegistrationStatus.idle;
  var _pushBusy = false;
  var _deletingAccount = false;
  String? _pushError;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_registerPush);
  }

  Future<void> _registerPush() async {
    if (_pushBusy) return;
    setState(() {
      _pushBusy = true;
      _pushError = null;
    });
    try {
      final status = await ref.read(pushRegistrarProvider).register();
      if (!mounted) return;
      setState(() => _push = status);
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() {
        _push = PushRegistrationStatus.failed;
        _pushError = error.userMessage;
      });
    } finally {
      if (mounted) setState(() => _pushBusy = false);
    }
  }

  Future<void> _editName(String current) async {
    final saved = await showDialog<String>(
      context: context,
      builder: (context) => _EditNameDialog(initial: current),
    );
    if (saved == null || !mounted) return;
    try {
      await ref.read(authControllerProvider.notifier).updateProfile(
            displayName: saved,
          );
    } on AppException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.userMessage)),
      );
    }
  }

  Future<void> _confirmDeleteAccount() async {
    if (_deletingAccount) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final errorColor = Theme.of(context).colorScheme.error;
        return AlertDialog(
          title: Text('settings.deleteAccountTitle'.tr()),
          content: Text('settings.deleteAccountBody'.tr()),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text('common.cancel'.tr()),
            ),
            TextButton(
              key: const Key('settings-confirm-delete-account'),
              style: TextButton.styleFrom(foregroundColor: errorColor),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text('settings.deleteAccountConfirm'.tr()),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deletingAccount = true);
    try {
      await ref.read(authControllerProvider.notifier).deleteAccount();
    } on AppException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.userMessage)),
      );
    } finally {
      if (mounted) setState(() => _deletingAccount = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    final user = ref.watch(authControllerProvider).user;
    final text = Theme.of(context).textTheme;
    final name = user?.displayName ?? '';
    final email = user?.email ?? '';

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
            'settings.title'.tr(),
            style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: AppSpacing.md),
          AppCard(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.isEmpty ? email : name,
                        style: text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (name.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          email,
                          style: text.bodySmall?.copyWith(
                            color: context.appColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                TextButton.icon(
                  key: const Key('settings-edit-name'),
                  onPressed: () => _editName(name),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: Text('settings.editName'.tr()),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'settings.preferences'.tr(),
            style: text.labelMedium?.copyWith(
              color: context.appColors.textMuted,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          AppCard(
            child: Column(
              children: [
                _PreferenceRow(
                  icon: Icons.translate,
                  title: 'settings.language'.tr(),
                  body: 'settings.languageBody'.tr(),
                  control: SegmentedButton<Locale>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: AppLocales.arabic,
                        label: Text('settings.languageArabic'.tr()),
                      ),
                      ButtonSegment(
                        value: AppLocales.english,
                        label: Text('settings.languageEnglish'.tr()),
                      ),
                    ],
                    selected: {context.locale},
                    onSelectionChanged: (selection) async {
                      final locale = selection.first;
                      await context.setLocale(locale);
                      if (!context.mounted) return;
                      try {
                        await ref
                            .read(authControllerProvider.notifier)
                            .updateProfile(
                              locale: AppLocales.toApiTag(locale),
                            );
                      } on AppException catch (error) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(error.userMessage)),
                        );
                      }
                    },
                  ),
                ),
                const Divider(height: AppSpacing.lg),
                _PreferenceRow(
                  icon: Icons.palette_outlined,
                  title: 'settings.theme'.tr(),
                  body: 'settings.themeBody'.tr(),
                  control: SegmentedButton<ThemeMode>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: ThemeMode.light,
                        label: Text('settings.themeLight'.tr()),
                        icon: const Icon(Icons.light_mode_outlined),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        label: Text('settings.themeDark'.tr()),
                        icon: const Icon(Icons.dark_mode_outlined),
                      ),
                    ],
                    selected: {
                      themeMode == ThemeMode.dark
                          ? ThemeMode.dark
                          : ThemeMode.light,
                    },
                    onSelectionChanged: (selection) async {
                      final mode = selection.first;
                      await ref.read(themeModeProvider.notifier).setMode(mode);
                      try {
                        await ref
                            .read(authControllerProvider.notifier)
                            .updateProfile(theme: mode.name);
                      } on AppException catch (error) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(error.userMessage)),
                        );
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppCard(
            child: Row(
              children: [
                const Icon(Icons.notifications_outlined),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('settings.pushTitle'.tr(), style: text.titleSmall),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        _pushError ??
                            (_push == PushRegistrationStatus.registered
                                ? 'settings.pushRegistered'.tr()
                                : 'settings.pushUnavailable'.tr()),
                        style: text.bodySmall?.copyWith(
                          color: context.appColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_pushBusy)
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Switch(
                    key: const Key('settings-push-switch'),
                    value: _push == PushRegistrationStatus.registered,
                    onChanged: (enabled) {
                      if (enabled) _registerPush();
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'settings.notificationTypes'.tr(),
            style: text.labelMedium?.copyWith(
              color: context.appColors.textMuted,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          _NotificationPreferencesCard(
            onError: (message) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(message)),
              );
            },
          ),
          const SizedBox(height: AppSpacing.lg),
          OutlinedButton.icon(
            key: const Key('settings-sign-out'),
            onPressed: () =>
                ref.read(authControllerProvider.notifier).signOut(),
            icon: const Icon(Icons.logout),
            label: Text('settings.signOut'.tr()),
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            key: const Key('settings-delete-account'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
              side: BorderSide(
                color: Theme.of(context)
                    .colorScheme
                    .error
                    .withValues(alpha: 0.5),
              ),
            ),
            onPressed: _deletingAccount ? null : _confirmDeleteAccount,
            icon: _deletingAccount
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.delete_forever_outlined),
            label: Text('settings.deleteAccount'.tr()),
          ),
        ],
      ),
    );
  }
}

class _NotificationPreferencesCard extends ConsumerWidget {
  const _NotificationPreferencesCard({required this.onError});

  final void Function(String message) onError;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncPrefs = ref.watch(notificationPreferencesProvider);
    final text = Theme.of(context).textTheme;

    return AppCard(
      child: asyncPrefs.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
          child: Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
        error: (_, _) => Text(
          'settings.notificationPrefsError'.tr(),
          style: text.bodySmall?.copyWith(color: context.appColors.textMuted),
        ),
        data: (prefs) => Column(
          children: [
            _NotificationToggleRow(
              keyName: 'settings-notif-budget',
              title: 'settings.notifBudgetTitle'.tr(),
              body: 'settings.notifBudgetBody'.tr(),
              value: prefs.budgetAlert,
              onChanged: (enabled) => _save(
                context,
                ref,
                () => ref
                    .read(notificationPreferencesProvider.notifier)
                    .setBudgetAlert(enabled),
              ),
            ),
            const Divider(height: AppSpacing.lg),
            _NotificationToggleRow(
              keyName: 'settings-notif-weekly',
              title: 'settings.notifWeeklyTitle'.tr(),
              body: 'settings.notifWeeklyBody'.tr(),
              value: prefs.weeklySummary,
              onChanged: (enabled) => _save(
                context,
                ref,
                () => ref
                    .read(notificationPreferencesProvider.notifier)
                    .setWeeklySummary(enabled),
              ),
            ),
            const Divider(height: AppSpacing.lg),
            _NotificationToggleRow(
              keyName: 'settings-notif-new-order',
              title: 'settings.notifNewOrderTitle'.tr(),
              body: 'settings.notifNewOrderBody'.tr(),
              value: prefs.newOrder,
              onChanged: (enabled) => _save(
                context,
                ref,
                () => ref
                    .read(notificationPreferencesProvider.notifier)
                    .setNewOrder(enabled),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } on AppException catch (error) {
      onError(error.userMessage);
    }
  }
}

class _NotificationToggleRow extends StatelessWidget {
  const _NotificationToggleRow({
    required this.keyName,
    required this.title,
    required this.body,
    required this.value,
    required this.onChanged,
  });

  final String keyName;
  final String title;
  final String body;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: text.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              Text(
                body,
                style: text.bodySmall?.copyWith(
                  color: context.appColors.textMuted,
                ),
              ),
            ],
          ),
        ),
        Switch(
          key: Key(keyName),
          value: value,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _PreferenceRow extends StatelessWidget {
  const _PreferenceRow({
    required this.icon,
    required this.title,
    required this.body,
    required this.control,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget control;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 20, color: context.appColors.textMuted),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: text.titleSmall),
                  Text(
                    body,
                    style: text.bodySmall?.copyWith(
                      color: context.appColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Align(alignment: AlignmentDirectional.centerStart, child: control),
      ],
    );
  }
}

class _EditNameDialog extends StatefulWidget {
  const _EditNameDialog({required this.initial});

  final String initial;

  @override
  State<_EditNameDialog> createState() => _EditNameDialogState();
}

class _EditNameDialogState extends State<_EditNameDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'settings.nameRequired'.tr());
      return;
    }
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('settings.editNameTitle'.tr()),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppTextField(
            controller: _controller,
            label: 'settings.nameLabel'.tr(),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            FormErrorBanner(message: _error!),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('common.cancel'.tr()),
        ),
        TextButton(
          key: const Key('settings-save-name'),
          onPressed: _save,
          child: Text('common.save'.tr()),
        ),
      ],
    );
  }
}
