import 'package:flutter/material.dart';

/// Design tokens for the native screens.
///
/// They mirror the React portal: its `@ui-kit/components` 0.67.8 and the
/// computed styles of its login page (design-system-summary.md). The portal is
/// light-only.
abstract final class AppColors {
  /// Brand primary (portal `--primary-500`). See [PrimaryScale] for its states.
  static const primary = Color(0xFF009EAA);

  static const background = Color(0xFFFFFFFF);
  static const surface = Color(0xFFFFFFFF);

  /// `--gray-600`, `--gray-450`, `--gray-350`.
  static const textPrimary = Color(0xFF181D27);
  static const textSecondary = Color(0xFF535862);
  static const textTertiary = Color(0xFFA4A7AE);

  /// Label of a tab that is not selected (`--gray-500`).
  static const tabLabel = Color(0xFF414651);

  /// The browser's own placeholder color: the portal sets none.
  static const placeholder = Color(0xFF757575);

  /// Cards and dividers (`--gray-200`).
  static const border = Color(0xFFE9EAEB);

  /// Inputs (`--gray-350`) and disabled inputs (`--gray-300`).
  static const inputBorder = Color(0xFFA4A7AE);
  static const inputBorderDisabled = Color(0xFFD5D7DA);

  /// Error texts and the border of an invalid input (`--danger-600`).
  static const error = Color(0xFFC8303F);

  static const sheetHandle = Color(0xFF79747E);

  /// The dots of a loading button (`--gray-300` to `--gray-600`).
  static const loadingDots = [Color(0xFFD5D7DA), Color(0xFF717680), Color(0xFF414651), Color(0xFF181D27)];
}

/// The states of the primary color. The portal has fixed values for its own
/// primary; the same steps are used for the color of an academy
/// (`branding.primaryColor`).
@immutable
class PrimaryScale {
  PrimaryScale.of(this.shade500)
      : shade50 = _mix(shade500, 0xFF, 0.10),
        shade100 = _mix(shade500, 0xFF, 0.31),
        shade600 = _mix(shade500, 0x00, 0.91),
        shade700 = _mix(shade500, 0x00, 0.71);

  /// Hovered and pressed background of secondary and text buttons.
  final Color shade50;
  final Color shade100;

  final Color shade500;

  /// Hovered and pressed background of primary buttons.
  final Color shade600;
  final Color shade700;

  /// [share] of [color], the rest is white (0xFF) or black (0x00).
  static Color _mix(Color color, int other, double share) {
    int channel(double value) => (value * 255 * share + other * (1 - share)).round();
    return Color.fromARGB(0xFF, channel(color.r), channel(color.g), channel(color.b));
  }
}

abstract final class AppRadii {
  static const button = BorderRadius.all(Radius.circular(8));
  static const field = BorderRadius.all(Radius.circular(12));
  static const message = field;
  static const card = BorderRadius.all(Radius.circular(16));
  static const dialog = BorderRadius.all(Radius.circular(20));
  static const logo = BorderRadius.all(Radius.circular(25));
  static const sheet = BorderRadius.vertical(top: Radius.circular(28));
}

abstract final class AppSizes {
  static const double button = 40;
  static const double field = 48;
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

  /// The portal's Persian text styles, under the closest Material names.
  static const textTheme = TextTheme(
    titleLarge: TextStyle(fontSize: 18, height: 32 / 18, fontWeight: FontWeight.w600, letterSpacing: 0), // title-md
    titleMedium: TextStyle(fontSize: 16, height: 28 / 16, fontWeight: FontWeight.w500, letterSpacing: 0), // title-sm
    titleSmall: TextStyle(fontSize: 14, height: 28 / 14, fontWeight: FontWeight.w500, letterSpacing: 0), // button-md
    bodyLarge: TextStyle(fontSize: 16, height: 32 / 16, fontWeight: FontWeight.w400, letterSpacing: 0), // body-lg
    bodyMedium: TextStyle(fontSize: 14, height: 28 / 14, fontWeight: FontWeight.w400, letterSpacing: 0), // body-md
    bodySmall: TextStyle(fontSize: 12, height: 24 / 12, fontWeight: FontWeight.w400, letterSpacing: 0), // body-sm
    labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, letterSpacing: 0), // the label of a button
  );
}
