import 'package:flutter/material.dart';
import 'app_colors.dart';
import 'section_widgets.dart';
import '../../features/settings/accessibility_preferences.dart';

/// Tema compartido por teléfono y tablet, alineado con el logo de AgeCare.
class AppTheme {
  AppTheme._();

  static const _transitions = PageTransitionsTheme(builders: {
    TargetPlatform.android: SectionPageTransitions(),
    TargetPlatform.iOS: SectionCupertinoTransitions(),
    TargetPlatform.macOS: SectionPageTransitions(),
    TargetPlatform.windows: SectionPageTransitions(),
    TargetPlatform.linux: SectionPageTransitions(),
    TargetPlatform.fuchsia: SectionPageTransitions(),
  });

  static TextTheme _legible(TextTheme text) => text.copyWith(
        displayLarge: text.displayLarge?.copyWith(height: 1.24),
        displayMedium: text.displayMedium?.copyWith(height: 1.24),
        displaySmall: text.displaySmall?.copyWith(height: 1.24),
        headlineLarge: text.headlineLarge?.copyWith(height: 1.24),
        headlineMedium: text.headlineMedium?.copyWith(height: 1.24),
        headlineSmall: text.headlineSmall?.copyWith(height: 1.24),
        titleLarge: text.titleLarge?.copyWith(height: 1.24),
        titleMedium: text.titleMedium?.copyWith(height: 1.24),
        titleSmall: text.titleSmall?.copyWith(height: 1.24, letterSpacing: .15),
        bodyLarge: text.bodyLarge?.copyWith(height: 1.4),
        bodyMedium: text.bodyMedium?.copyWith(height: 1.4),
        bodySmall: text.bodySmall?.copyWith(height: 1.4, letterSpacing: .2),
        labelLarge: text.labelLarge?.copyWith(height: 1.25),
        labelMedium:
            text.labelMedium?.copyWith(height: 1.25, letterSpacing: .2),
        labelSmall: text.labelSmall?.copyWith(height: 1.25, letterSpacing: .2),
      );

  static Color _primary(AgeCareAccent accent) => switch (accent) {
        AgeCareAccent.brand => AppColors.brandIndigo,
        AgeCareAccent.teal => const Color(0xFF075E55),
        AgeCareAccent.plum => const Color(0xFF6A356C),
      };

  static ThemeData dark({
    bool highContrast = false,
    AgeCareAccent accent = AgeCareAccent.brand,
  }) {
    final scheme = ColorScheme.fromSeed(
      seedColor: _primary(accent),
      brightness: Brightness.dark,
      contrastLevel: highContrast ? .5 : 0,
    ).copyWith(
      secondary: AppColors.brandLavender,
      onSecondary: AppColors.textPrimary,
      tertiary: AppColors.brandGold,
      onTertiary: AppColors.textPrimary,
    );
    final base = ThemeData(
      useMaterial3: true,
      pageTransitionsTheme: _transitions,
      colorScheme: scheme,
      fontFamily: 'NunitoSans',
      scaffoldBackgroundColor: scheme.surface,
    );
    final shape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
    return base.copyWith(
      textTheme: _legible(base.textTheme),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          minimumSize: const Size.fromHeight(52),
          shape: shape,
          textStyle: base.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          shape: shape,
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainer,
        elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
              color: highContrast ? scheme.outline : scheme.outlineVariant),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
              fontFamily: 'NunitoSans',
              fontSize: 12.5,
              height: 1.24,
              letterSpacing: .15,
              color: scheme.onSurface,
              fontWeight: states.contains(WidgetState.selected)
                  ? FontWeight.w800
                  : FontWeight.w600,
            )),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }

  static ThemeData light(
      {bool highContrast = false, AgeCareAccent accent = AgeCareAccent.brand}) {
    final primary = _primary(accent);
    final tint = switch (accent) {
      AgeCareAccent.brand => AppColors.blueSoft,
      AgeCareAccent.teal => const Color(0xFFD5F0E8),
      AgeCareAccent.plum => const Color(0xFFF4DEF2),
    };
    final scheme = ColorScheme.fromSeed(
      seedColor: accent == AgeCareAccent.brand ? AppColors.brandBlue : primary,
      contrastLevel: highContrast ? .5 : 0,
    ).copyWith(
      primary: primary,
      onPrimary: Colors.white,
      primaryContainer: tint,
      onPrimaryContainer: primary,
      secondary: AppColors.brandLavender,
      onSecondary: AppColors.textPrimary,
      secondaryContainer:
          accent == AgeCareAccent.brand ? AppColors.brandSoft : tint,
      onSecondaryContainer: primary,
      tertiary: AppColors.brandGold,
      onTertiary: AppColors.textPrimary,
      tertiaryContainer: AppColors.goldSoft,
      onTertiaryContainer: AppColors.textPrimary,
      error: AppColors.attention600,
      onError: Colors.white,
      errorContainer: AppColors.attention100,
      onErrorContainer: AppColors.textPrimary,
      surface: AppColors.surface,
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
        visualDensity: VisualDensity.standard,
        pageTransitionsTheme: _transitions,
        colorScheme: scheme,
        fontFamily: 'NunitoSans',
        scaffoldBackgroundColor: AppColors.surfaceBg);
    final text = _legible(base.textTheme).apply(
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
          elevation: highContrast ? 0 : 1,
          shadowColor: AppColors.cardShadow,
          surfaceTintColor: Colors.transparent,
          margin: const EdgeInsets.symmetric(vertical: 6),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(
                  color: highContrast ? Colors.black : AppColors.border))),
      elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: Colors.white,
              disabledBackgroundColor: AppColors.surfaceSunken,
              minimumSize: const Size.fromHeight(52),
              shape: shape,
              textStyle:
                  text.labelLarge?.copyWith(fontWeight: FontWeight.w700))),
      outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
              foregroundColor: primary,
              side: BorderSide(color: primary, width: 1.5),
              minimumSize: const Size.fromHeight(52),
              shape: shape)),
      textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
              foregroundColor: primary, minimumSize: const Size(48, 48))),
      navigationBarTheme: NavigationBarThemeData(
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          elevation: 2,
          shadowColor: AppColors.cardShadow,
          indicatorColor: tint,
          labelTextStyle: WidgetStateProperty.resolveWith((states) =>
              text.labelMedium?.copyWith(
                  fontFamily: 'NunitoSans',
                  fontSize: 12.5,
                  height: 1.24,
                  letterSpacing: .15,
                  color: states.contains(WidgetState.selected)
                      ? primary
                      : AppColors.textSecondary,
                  fontWeight: states.contains(WidgetState.selected)
                      ? FontWeight.w800
                      : FontWeight.w600))),
      chipTheme: base.chipTheme.copyWith(
          backgroundColor: AppColors.surface,
          selectedColor: tint,
          labelStyle: text.labelLarge?.copyWith(color: primary),
          side: const BorderSide(color: AppColors.border)),
      inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppColors.surface,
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
              borderSide: BorderSide(color: primary, width: 2)),
          errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide:
                  const BorderSide(color: AppColors.attention600, width: 1.6)),
          labelStyle:
              text.bodyMedium?.copyWith(color: AppColors.textSecondary)),
    );
  }
}
