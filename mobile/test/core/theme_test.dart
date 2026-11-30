import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_workspace/core/theme/app_colors.dart';
import 'package:my_workspace/core/theme/app_spacing.dart';
import 'package:my_workspace/core/theme/app_theme.dart';

void main() {
  final light = AppTheme.light(useGoogleFonts: false);
  final dark = AppTheme.dark(useGoogleFonts: false);

  test('light theme uses Stitch Bayt tokens', () {
    final s = light.colorScheme;
    expect(light.brightness, Brightness.light);
    expect(s.primary, const Color(0xFF006948));
    expect(s.onPrimary, const Color(0xFFFFFFFF));
    expect(s.primaryContainer, const Color(0xFF00855D));
    expect(s.secondary, const Color(0xFF006A61));
    expect(s.tertiary, const Color(0xFF825100));
    expect(s.surface, const Color(0xFFFAF8FF));
    expect(s.surfaceContainerLowest, const Color(0xFFFFFFFF));
    expect(s.surfaceContainerLow, const Color(0xFFF2F3FF));
    expect(s.surfaceContainer, const Color(0xFFEAEDFF));
    expect(s.surfaceContainerHigh, const Color(0xFFE2E7FF));
    expect(s.onSurface, const Color(0xFF131B2E));
    expect(s.onSurfaceVariant, const Color(0xFF3D4A42));
    expect(s.outline, const Color(0xFF6D7A72));
    expect(s.outlineVariant, const Color(0xFFBCCAC0));
    expect(s.error, const Color(0xFFBA1A1A));
    expect(s.errorContainer, const Color(0xFFFFDAD6));
    expect(AppPalette.brandAccent, const Color(0xFF059669));
  });

  test('dark theme uses Nocturnal Emerald & Slate tokens', () {
    final s = dark.colorScheme;
    expect(dark.brightness, Brightness.dark);
    expect(s.surface, const Color(0xFF0B1326));
    expect(s.primary, const Color(0xFF4EDEA3));
    expect(s.primaryContainer, const Color(0xFF10B981));
    expect(s.onPrimary, const Color(0xFF003824));
    expect(s.secondary, const Color(0xFF45DFA4));
    expect(s.tertiary, const Color(0xFFFFB95F));
    expect(s.onSurface, const Color(0xFFDAE2FD));
    expect(s.onSurfaceVariant, const Color(0xFFBBCABF));
    expect(s.outline, const Color(0xFF86948A));
    expect(s.error, const Color(0xFFFFB4AB));
    expect(s.surfaceContainer, AppPalette.darkSurfaceRaised);
    expect(s.surfaceContainerHighest, AppPalette.darkSurfaceOverlay);
    expect(AppPalette.darkSurfaceBase, const Color(0xFF0F172A));
  });

  test('both themes expose semantic extension tokens', () {
    expect(light.extension<AppColorsExtension>(), isNotNull);
    expect(dark.extension<AppColorsExtension>(), isNotNull);
    expect(
      dark.extension<AppColorsExtension>()!.textPrimary,
      const Color(0xFFF8FAFC),
    );
    expect(
      dark.extension<AppColorsExtension>()!.textMuted,
      const Color(0xFFCBD5E1),
    );
  });

  test('spacing scale and card radii follow the ticket', () {
    expect(
      [
        AppSpacing.xs,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.xl,
      ],
      [4, 8, 16, 24, 32],
    );
    expect(AppRadius.compact, inInclusiveRange(12, 16));
    expect(AppRadius.card, inInclusiveRange(12, 16));
    for (final theme in [light, dark]) {
      final shape = theme.cardTheme.shape! as RoundedRectangleBorder;
      final radius = (shape.borderRadius as BorderRadius).topLeft.x;
      expect(radius, inInclusiveRange(12, 16));
    }
  });
}
