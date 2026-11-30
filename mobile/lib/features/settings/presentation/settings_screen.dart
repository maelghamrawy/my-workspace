import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/app_locales.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/theme_mode_provider.dart';
import '../../../core/widgets/app_card.dart';
import '../../auth/presentation/providers/auth_controller.dart';

/// Language, appearance and account. No avatars.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final user = ref.watch(authControllerProvider).user;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: Text('settings.title'.tr())),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          _SectionTitle('settings.language'.tr()),
          AppCard(
            child: SegmentedButton<Locale>(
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
                await ref
                    .read(authControllerProvider.notifier)
                    .syncPreferences(locale: AppLocales.toApiTag(locale));
              },
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          _SectionTitle('settings.theme'.tr()),
          AppCard(
            child: SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text('settings.themeSystem'.tr()),
                  icon: const Icon(Icons.brightness_auto_outlined),
                ),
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
              selected: {themeMode},
              onSelectionChanged: (selection) async {
                final mode = selection.first;
                await ref.read(themeModeProvider.notifier).setMode(mode);
                await ref
                    .read(authControllerProvider.notifier)
                    .syncPreferences(theme: mode.name);
              },
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          _SectionTitle('settings.account'.tr()),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (user != null) ...[
                  Text(user.displayName, style: text.titleMedium),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    user.email,
                    style: text.bodyMedium?.copyWith(
                      color: context.appColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                OutlinedButton.icon(
                  onPressed: () =>
                      ref.read(authControllerProvider.notifier).signOut(),
                  icon: const Icon(Icons.logout),
                  label: Text('settings.signOut'.tr()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: context.appColors.textMuted,
            ),
      ),
    );
  }
}
