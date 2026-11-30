import 'package:material_ui/material_ui.dart';

/// Raw Stitch palette values. Feature widgets must not use these directly;
/// they read colors from `Theme.of(context).colorScheme` or [AppColorsExtension].
abstract final class AppPalette {
  // Light — Bayt Grocery & Pantry Tracker
  static const Color lightPrimary = Color(0xFF006948);
  static const Color lightOnPrimary = Color(0xFFFFFFFF);
  static const Color lightPrimaryContainer = Color(0xFF00855D);
  static const Color lightOnPrimaryContainer = Color(0xFFFFFFFF);
  static const Color lightSecondary = Color(0xFF006A61);
  static const Color lightOnSecondary = Color(0xFFFFFFFF);
  static const Color lightTertiary = Color(0xFF825100);
  static const Color lightOnTertiary = Color(0xFFFFFFFF);
  static const Color lightBackground = Color(0xFFFAF8FF);
  static const Color lightSurface = Color(0xFFFAF8FF);
  static const Color lightSurfaceContainerLowest = Color(0xFFFFFFFF);
  static const Color lightSurfaceContainerLow = Color(0xFFF2F3FF);
  static const Color lightSurfaceContainer = Color(0xFFEAEDFF);
  static const Color lightSurfaceContainerHigh = Color(0xFFE2E7FF);
  static const Color lightOnSurface = Color(0xFF131B2E);
  static const Color lightOnSurfaceVariant = Color(0xFF3D4A42);
  static const Color lightOutline = Color(0xFF6D7A72);
  static const Color lightOutlineVariant = Color(0xFFBCCAC0);
  static const Color lightError = Color(0xFFBA1A1A);
  static const Color lightOnError = Color(0xFFFFFFFF);
  static const Color lightErrorContainer = Color(0xFFFFDAD6);

  /// Stitch `overridePrimaryColor` — brand accent for CTAs.
  static const Color brandAccent = Color(0xFF059669);

  // Dark — Nocturnal Emerald & Slate
  static const Color darkBackground = Color(0xFF0B1326);
  static const Color darkSurface = Color(0xFF0B1326);
  static const Color darkSurfaceBase = Color(0xFF0F172A);
  static const Color darkSurfaceRaised = Color(0xFF1E293B);
  static const Color darkSurfaceOverlay = Color(0xFF334155);
  static const Color darkPrimary = Color(0xFF4EDEA3);
  static const Color darkPrimaryContainer = Color(0xFF10B981);
  static const Color darkOnPrimary = Color(0xFF003824);
  static const Color darkOnPrimaryContainer = Color(0xFF003824);
  static const Color darkSecondary = Color(0xFF45DFA4);
  static const Color darkOnSecondary = Color(0xFF003824);
  static const Color darkTertiary = Color(0xFFFFB95F);
  static const Color darkOnTertiary = Color(0xFF462A00);
  static const Color darkOnSurface = Color(0xFFDAE2FD);
  static const Color darkOnSurfaceVariant = Color(0xFFBBCABF);
  static const Color darkOutline = Color(0xFF86948A);
  static const Color darkOutlineVariant = Color(0xFF3D4A42);
  static const Color darkTextPrimary = Color(0xFFF8FAFC);
  static const Color darkTextMuted = Color(0xFFCBD5E1);
  static const Color darkError = Color(0xFFFFB4AB);
  static const Color darkOnError = Color(0xFF690005);
  static const Color darkErrorContainer = Color(0xFF93000A);
}

/// Semantic tokens that do not map onto Material's [ColorScheme].
@immutable
class AppColorsExtension extends ThemeExtension<AppColorsExtension> {
  const AppColorsExtension({
    required this.brandAccent,
    required this.onBrandAccent,
    required this.textPrimary,
    required this.textMuted,
    required this.cardBackground,
    required this.cardBorder,
  });

  final Color brandAccent;
  final Color onBrandAccent;
  final Color textPrimary;
  final Color textMuted;
  final Color cardBackground;
  final Color cardBorder;

  static const AppColorsExtension light = AppColorsExtension(
    brandAccent: AppPalette.brandAccent,
    onBrandAccent: Color(0xFFFFFFFF),
    textPrimary: AppPalette.lightOnSurface,
    textMuted: AppPalette.lightOnSurfaceVariant,
    cardBackground: AppPalette.lightSurfaceContainerLowest,
    cardBorder: AppPalette.lightOutlineVariant,
  );

  static const AppColorsExtension dark = AppColorsExtension(
    brandAccent: AppPalette.darkPrimaryContainer,
    onBrandAccent: AppPalette.darkOnPrimary,
    textPrimary: AppPalette.darkTextPrimary,
    textMuted: AppPalette.darkTextMuted,
    cardBackground: AppPalette.darkSurfaceRaised,
    cardBorder: AppPalette.darkSurfaceOverlay,
  );

  @override
  AppColorsExtension copyWith({
    Color? brandAccent,
    Color? onBrandAccent,
    Color? textPrimary,
    Color? textMuted,
    Color? cardBackground,
    Color? cardBorder,
  }) {
    return AppColorsExtension(
      brandAccent: brandAccent ?? this.brandAccent,
      onBrandAccent: onBrandAccent ?? this.onBrandAccent,
      textPrimary: textPrimary ?? this.textPrimary,
      textMuted: textMuted ?? this.textMuted,
      cardBackground: cardBackground ?? this.cardBackground,
      cardBorder: cardBorder ?? this.cardBorder,
    );
  }

  @override
  AppColorsExtension lerp(ThemeExtension<AppColorsExtension>? other, double t) {
    if (other is! AppColorsExtension) return this;
    return AppColorsExtension(
      brandAccent: Color.lerp(brandAccent, other.brandAccent, t)!,
      onBrandAccent: Color.lerp(onBrandAccent, other.onBrandAccent, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      cardBackground: Color.lerp(cardBackground, other.cardBackground, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
    );
  }
}

extension AppThemeContext on BuildContext {
  AppColorsExtension get appColors =>
      Theme.of(this).extension<AppColorsExtension>()!;
}
