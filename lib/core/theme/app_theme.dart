import 'package:flutter/material.dart';
import 'app_colors.dart';

/// Tema compartido por teléfono y tablet, alineado con el logo de AgeCare.
class AppTheme {
  AppTheme._();
  static ThemeData light({bool highContrast = false}) {
    final scheme =
        ColorScheme.fromSeed(seedColor: AppColors.brandBlue).copyWith(
      primary: AppColors.brandIndigo,
      onPrimary: Colors.white,
      primaryContainer: AppColors.blueSoft,
      onPrimaryContainer: AppColors.brandIndigo,
      secondary: AppColors.brandLavender,
      onSecondary: AppColors.textPrimary,
      secondaryContainer: AppColors.brandSoft,
      onSecondaryContainer: AppColors.brandIndigo,
      tertiary: AppColors.brandGold,
      onTertiary: AppColors.textPrimary,
      tertiaryContainer: AppColors.goldSoft,
      onTertiaryContainer: AppColors.textPrimary,
      error: AppColors.attention600,
      onError: Colors.white,
      errorContainer: AppColors.attention100,
      onErrorContainer: AppColors.textPrimary,
      surface: AppColors.surfaceCard,
      onSurface: highContrast ? Colors.black : AppColors.textPrimary,
      surfaceContainerLow: AppColors.surfaceBg,
      surfaceContainer: AppColors.surfaceSunken,
      surfaceContainerHigh: AppColors.brandSoft,
      onSurfaceVariant: highContrast ? Colors.black : AppColors.textSecondary,
      outline: highContrast ? Colors.black : AppColors.textSecondary,
      outlineVariant: AppColors.border,
    );
    final base = ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        fontFamily: 'NunitoSans',
        scaffoldBackgroundColor: AppColors.surfaceBg);
    final text = base.textTheme.apply(
        bodyColor: highContrast ? Colors.black : AppColors.textPrimary,
        displayColor: AppColors.textPrimary);
    final shape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
    return base.copyWith(
      textTheme: text,
      appBarTheme: AppBarTheme(
          backgroundColor: AppColors.surfaceBg,
          foregroundColor: AppColors.textPrimary,
          elevation: 0,
          titleTextStyle:
              text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
      cardTheme: CardThemeData(
          color: AppColors.surfaceCard,
          elevation: 0,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: const BorderSide(color: AppColors.border))),
      elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.brandIndigo,
              foregroundColor: Colors.white,
              disabledBackgroundColor: AppColors.surfaceSunken,
              minimumSize: const Size.fromHeight(52),
              shape: shape,
              textStyle:
                  text.labelLarge?.copyWith(fontWeight: FontWeight.w700))),
      outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.brandIndigo,
              side: const BorderSide(color: AppColors.brandIndigo, width: 1.5),
              minimumSize: const Size.fromHeight(52),
              shape: shape)),
      textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
              foregroundColor: AppColors.brandIndigo,
              minimumSize: const Size(48, 48))),
      navigationBarTheme: NavigationBarThemeData(
          backgroundColor: AppColors.surfaceCard,
          indicatorColor: AppColors.brandSoft,
          labelTextStyle: WidgetStateProperty.resolveWith((states) =>
              text.labelMedium?.copyWith(
                  color: states.contains(WidgetState.selected)
                      ? AppColors.brandIndigo
                      : AppColors.textSecondary,
                  fontWeight: states.contains(WidgetState.selected)
                      ? FontWeight.w800
                      : FontWeight.w600))),
      chipTheme: base.chipTheme.copyWith(
          backgroundColor: AppColors.surfaceCard,
          selectedColor: AppColors.brandSoft,
          labelStyle: text.labelLarge?.copyWith(color: AppColors.brandIndigo),
          side: const BorderSide(color: AppColors.border)),
      inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppColors.surfaceCard,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: AppColors.border)),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: AppColors.border)),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide:
                  const BorderSide(color: AppColors.brandIndigo, width: 2)),
          errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide:
                  const BorderSide(color: AppColors.attention600, width: 1.6)),
          labelStyle:
              text.bodyMedium?.copyWith(color: AppColors.textSecondary)),
    );
  }
}
