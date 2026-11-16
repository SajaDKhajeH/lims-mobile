import 'package:flutter/widgets.dart';

/// Design tokens for the native screens (Splash, Academy Discovery, Offline).
///
/// Light palette mirrors the React portal (design-system-summary.md §1). The
/// portal is light-only, so the dark values below are local derivations.
abstract final class AppColors {
  /// Brand primary (portal primary scale 600).
  static const primary = Color(0xFF00909B);

  /// Portal primary scale 500.
  static const accent = Color(0xFF009EAA);

  static const backgroundLight = Color(0xFFFFFFFF);
  static const backgroundDark = Color(0xFF0F172A);
  static const surfaceLight = Color(0xFFFFFFFF);
  static const surfaceDark = Color(0xFF1E293B);

  static const textPrimary = Color(0xFF181D27);
  static const textSecondary = Color(0xFF535862);
  static const textTertiary = Color(0xFFA4A7AE);
  static const border = Color(0xFFE9EAEB);

  static const error = Color(0xFFDC3545);
  static const success = Color(0xFF38CB89);
  static const warning = Color(0xFFFFC107);
  static const info = Color(0xFF00A0D0);

  /// Derived (not in the portal): text on dark surfaces.
  static const textPrimaryOnDark = Color(0xFFF8FAFC);
  static const borderDark = Color(0xFF334155);
}

/// MIGRATION_SPEC.md §2: one 12px radius for cards, inputs and buttons.
abstract final class AppRadii {
  static const double base = 12;
  static const all = BorderRadius.all(Radius.circular(base));
  static const top = BorderRadius.vertical(top: Radius.circular(base));
}

abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
}

abstract final class AppTypography {
  /// Vazirmatn with Farsi digits (Vazirmatn-FD), bundled in assets/fonts.
  static const fontFamily = 'Vazirmatn';
}
