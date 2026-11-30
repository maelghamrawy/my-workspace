/// Spacing scale from the Stitch rem scale (1rem = 16 logical px).
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
}

/// Corner radii. Cards stay within 12–16 px (ticket constraint).
abstract final class AppRadius {
  static const double compact = 12;
  static const double card = 16;
  static const double pill = 999;
}
