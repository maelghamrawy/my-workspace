import 'package:material_ui/material_ui.dart';
import 'package:easy_localization/easy_localization.dart';

import '../theme/app_spacing.dart';

/// Bayt wordmark: kitchen icon + app name. No images.
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: scheme.primary,
            borderRadius: BorderRadius.circular(AppRadius.compact),
          ),
          child: Icon(Icons.kitchen_rounded, color: scheme.onPrimary, size: 24),
        ),
        const SizedBox(width: AppSpacing.sm),
        Text(
          'app.name'.tr(),
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.primary,
              ),
        ),
      ],
    );
  }
}
