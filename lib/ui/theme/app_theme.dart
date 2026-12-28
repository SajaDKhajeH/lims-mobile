import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_tokens.dart';

abstract final class AppTheme {
  /// White bars with dark icons (SRS §6). Android 15+ ignores the colors and
  /// shows what the app draws behind the bars, which is white too.
  static const systemBars = SystemUiOverlayStyle(
    statusBarColor: AppColors.background,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: AppColors.background,
    systemNavigationBarIconBrightness: Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );

  /// The only theme: the portal has no dark mode, so the shell has none.
  static ThemeData light({Color? primaryOverride}) {
    final primary = PrimaryScale.of(primaryOverride ?? AppColors.primary);

    final scheme = ColorScheme.fromSeed(seedColor: primary.shade500).copyWith(
      primary: primary.shade500,
      onPrimary: Colors.white,
      primaryContainer: primary.shade50,
      onPrimaryContainer: primary.shade500,
      secondary: primary.shade500,
      onSecondary: Colors.white,
      surface: AppColors.surface,
      onSurface: AppColors.textPrimary,
      onSurfaceVariant: AppColors.textSecondary,
      outline: AppColors.border,
      outlineVariant: AppColors.border,
      error: AppColors.error,
    );
    final textTheme = AppTypography.textTheme.apply(
      fontFamily: AppTypography.fontFamily,
      bodyColor: AppColors.textPrimary,
      displayColor: AppColors.textPrimary,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: AppTypography.fontFamily,
      textTheme: textTheme,
      scaffoldBackgroundColor: AppColors.background,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        centerTitle: true,
        systemOverlayStyle: systemBars,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: _buttonStyle(
          textTheme,
          background: _states(primary.shade500, hovered: primary.shade600, pressed: primary.shade700),
          // White on the faded background, as the portal's opacity of 0.5 gives.
          foreground: const WidgetStatePropertyAll(Colors.white),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: _buttonStyle(
          textTheme,
          background: _states(AppColors.surface, hovered: primary.shade50, pressed: primary.shade100),
          foreground: _states(primary.shade500),
          side: WidgetStateProperty.resolveWith((states) => BorderSide(color: _states(primary.shade500).resolve(states))),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: _buttonStyle(
          textTheme,
          background: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? Colors.transparent
                : _states(primary.shade50.withValues(alpha: 0), hovered: primary.shade50, pressed: primary.shade100)
                    .resolve(states),
          ),
          foreground: _states(primary.shade500, hovered: primary.shade600, pressed: primary.shade700),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        // 10 + a line of 28 + 10 = AppSizes.field.
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 10),
        border: _inputBorder(AppColors.inputBorder),
        enabledBorder: _inputBorder(AppColors.inputBorder),
        // The portal does not change the border of a focused input.
        focusedBorder: _inputBorder(AppColors.inputBorder),
        disabledBorder: _inputBorder(AppColors.inputBorderDisabled),
        errorBorder: _inputBorder(AppColors.error),
        focusedErrorBorder: _inputBorder(AppColors.error),
        hintStyle: textTheme.bodyMedium?.copyWith(color: AppColors.placeholder),
        errorStyle: textTheme.bodySmall?.copyWith(color: AppColors.error, height: 16 / 12),
        prefixIconColor: AppColors.textTertiary,
        suffixIconColor: AppColors.textTertiary,
      ),
      cardTheme: const CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: AppRadii.card, side: BorderSide(color: AppColors.border)),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: primary.shade500,
        unselectedLabelColor: AppColors.tabLabel,
        labelStyle: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        unselectedLabelStyle: textTheme.titleSmall,
        indicator: UnderlineTabIndicator(borderSide: BorderSide(color: primary.shade500)),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        splashFactory: NoSplash.splashFactory,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: const Color(0x1A000000),
        barrierColor: const Color(0x4D000000),
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.dialog),
        titleTextStyle: textTheme.titleMedium,
        contentTextStyle: textTheme.bodyMedium,
        actionsPadding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: Color(0x66000000),
        showDragHandle: true,
        dragHandleColor: AppColors.sheetHandle,
        dragHandleSize: Size(32, 4),
        shape: RoundedRectangleBorder(borderRadius: AppRadii.sheet),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.message),
        contentTextStyle: textTheme.bodyLarge,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: primary.shade500),
      dividerTheme: const DividerThemeData(color: AppColors.border, space: 1),
    );
  }

  /// The portal's `button--medium`. Its height is 40; the area that reacts to a
  /// tap stays 48, so two buttons below each other have the portal's gap of 8.
  static ButtonStyle _buttonStyle(
    TextTheme textTheme, {
    required WidgetStateProperty<Color> background,
    required WidgetStateProperty<Color> foreground,
    WidgetStateProperty<BorderSide>? side,
  }) =>
      ButtonStyle(
        backgroundColor: background,
        foregroundColor: foreground,
        side: side,
        // The states have their own colors: no Material ripple over them.
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        splashFactory: NoSplash.splashFactory,
        elevation: const WidgetStatePropertyAll(0),
        minimumSize: const WidgetStatePropertyAll(Size(0, AppSizes.button)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: AppSpacing.md)),
        textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
        shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: AppRadii.button)),
      );

  /// A disabled button of the portal is the normal one with an opacity of 0.5.
  static WidgetStateProperty<Color> _states(Color normal, {Color? hovered, Color? pressed}) =>
      WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return normal.withValues(alpha: 0.5);
        if (states.contains(WidgetState.pressed)) return pressed ?? normal;
        if (states.contains(WidgetState.hovered)) return hovered ?? normal;
        return normal;
      });

  static OutlineInputBorder _inputBorder(Color color) =>
      OutlineInputBorder(borderRadius: AppRadii.field, borderSide: BorderSide(color: color));
}
