import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';
import 'app_spacing.dart';

/// Builds Stitch-based Light and Dark [ThemeData].
abstract final class AppTheme {
  static const ColorScheme lightColorScheme = ColorScheme(
    brightness: Brightness.light,
    primary: AppPalette.lightPrimary,
    onPrimary: AppPalette.lightOnPrimary,
    primaryContainer: AppPalette.lightPrimaryContainer,
    onPrimaryContainer: AppPalette.lightOnPrimaryContainer,
    secondary: AppPalette.lightSecondary,
    onSecondary: AppPalette.lightOnSecondary,
    tertiary: AppPalette.lightTertiary,
    onTertiary: AppPalette.lightOnTertiary,
    error: AppPalette.lightError,
    onError: AppPalette.lightOnError,
    errorContainer: AppPalette.lightErrorContainer,
    onErrorContainer: Color(0xFF93000A),
    surface: AppPalette.lightSurface,
    onSurface: AppPalette.lightOnSurface,
    onSurfaceVariant: AppPalette.lightOnSurfaceVariant,
    outline: AppPalette.lightOutline,
    outlineVariant: AppPalette.lightOutlineVariant,
    surfaceContainerLowest: AppPalette.lightSurfaceContainerLowest,
    surfaceContainerLow: AppPalette.lightSurfaceContainerLow,
    surfaceContainer: AppPalette.lightSurfaceContainer,
    surfaceContainerHigh: AppPalette.lightSurfaceContainerHigh,
    surfaceContainerHighest: AppPalette.lightSurfaceContainerHigh,
    inverseSurface: AppPalette.lightOnSurface,
    onInverseSurface: AppPalette.lightBackground,
    inversePrimary: AppPalette.darkPrimary,
  );

  static const ColorScheme darkColorScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: AppPalette.darkPrimary,
    onPrimary: AppPalette.darkOnPrimary,
    primaryContainer: AppPalette.darkPrimaryContainer,
    onPrimaryContainer: AppPalette.darkOnPrimaryContainer,
    secondary: AppPalette.darkSecondary,
    onSecondary: AppPalette.darkOnSecondary,
    tertiary: AppPalette.darkTertiary,
    onTertiary: AppPalette.darkOnTertiary,
    error: AppPalette.darkError,
    onError: AppPalette.darkOnError,
    errorContainer: AppPalette.darkErrorContainer,
    onErrorContainer: AppPalette.darkError,
    surface: AppPalette.darkSurface,
    onSurface: AppPalette.darkOnSurface,
    onSurfaceVariant: AppPalette.darkOnSurfaceVariant,
    outline: AppPalette.darkOutline,
    outlineVariant: AppPalette.darkOutlineVariant,
    surfaceContainerLowest: AppPalette.darkSurfaceBase,
    surfaceContainerLow: AppPalette.darkSurfaceBase,
    surfaceContainer: AppPalette.darkSurfaceRaised,
    surfaceContainerHigh: AppPalette.darkSurfaceRaised,
    surfaceContainerHighest: AppPalette.darkSurfaceOverlay,
    inverseSurface: AppPalette.darkOnSurface,
    onInverseSurface: AppPalette.darkBackground,
    inversePrimary: AppPalette.lightPrimary,
  );

  static ThemeData light({Locale? locale, bool useGoogleFonts = true}) =>
      _build(
        scheme: lightColorScheme,
        extension: AppColorsExtension.light,
        locale: locale,
        useGoogleFonts: useGoogleFonts,
      );

  static ThemeData dark({Locale? locale, bool useGoogleFonts = true}) => _build(
        scheme: darkColorScheme,
        extension: AppColorsExtension.dark,
        locale: locale,
        useGoogleFonts: useGoogleFonts,
      );

  static ThemeData _build({
    required ColorScheme scheme,
    required AppColorsExtension extension,
    required Locale? locale,
    required bool useGoogleFonts,
  }) {
    final base = ThemeData(brightness: scheme.brightness, colorScheme: scheme);
    final textTheme = _textTheme(
      base.textTheme,
      locale: locale,
      useGoogleFonts: useGoogleFonts,
    ).apply(
      bodyColor: extension.textPrimary,
      displayColor: extension.textPrimary,
    );

    const inputRadius = BorderRadius.all(Radius.circular(AppRadius.card));
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: inputRadius,
          borderSide: BorderSide(color: color, width: width),
        );

    return base.copyWith(
      scaffoldBackgroundColor: scheme.surface,
      textTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[extension],
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: extension.cardBackground,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(color: extension.cardBorder),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLowest,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.md,
        ),
        border: border(scheme.outlineVariant),
        enabledBorder: border(scheme.outlineVariant),
        focusedBorder: border(scheme.primary, 2),
        errorBorder: border(scheme.error),
        focusedErrorBorder: border(scheme.error, 2),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          minimumSize: const Size.fromHeight(52),
          shape: const StadiumBorder(),
          textStyle: textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.primary,
          minimumSize: const Size.fromHeight(52),
          shape: const StadiumBorder(),
          side: BorderSide(color: scheme.outline),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.primary,
          shape: const StadiumBorder(),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.compact),
        ),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        indicatorColor: scheme.primary.withValues(alpha: 0.16),
        indicatorShape: const StadiumBorder(),
        height: 72,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelMedium?.copyWith(
            color: selected ? scheme.primary : extension.textMuted,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? scheme.primary : extension.textMuted,
          );
        }),
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  static TextTheme _textTheme(
    TextTheme base, {
    required Locale? locale,
    required bool useGoogleFonts,
  }) {
    if (!useGoogleFonts) return base;
    if (locale?.languageCode == 'ar') {
      return GoogleFonts.ibmPlexSansArabicTextTheme(base);
    }
    return GoogleFonts.ibmPlexSansTextTheme(base);
  }
}
