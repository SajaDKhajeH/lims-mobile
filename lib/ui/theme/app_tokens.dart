import 'package:flutter/widgets.dart';

/// Design tokens for the native screens (Splash, Academy Discovery, Offline),
/// as specified in MIGRATION_SPEC.md §2.
///
/// NOTE: design-system-summary.md (extracted from the React portal) still
/// documents #009EAA / IRANYekan X. MIGRATION_SPEC.md §2 is the authority for
/// these values until the two documents are reconciled.
abstract final class AppColors {
  static const primary = Color(0xFF2563EB);
  static const accent = Color(0xFF3B82F6);

  static const backgroundLight = Color(0xFFF8FAFC);
  static const backgroundDark = Color(0xFF0F172A);
  static const surfaceLight = Color(0xFFFFFFFF);
  static const surfaceDark = Color(0xFF1E293B);

  static const textPrimary = Color(0xFF0F172A);
  static const textSecondary = Color(0xFF64748B);
  static const border = Color(0xFFE2E8F0);

  static const error = Color(0xFFEF4444);
  static const success = Color(0xFF10B981);

  /// Derived (not in the spec): text on dark surfaces.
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
