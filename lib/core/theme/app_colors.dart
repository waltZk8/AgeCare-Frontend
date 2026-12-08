import 'package:flutter/material.dart';

/// Identidad visual derivada del logo oficial. Los colores clínicos tienen
/// significado propio y siempre se acompañan de texto e iconos.
class AppColors {
  AppColors._();
  static const brandBlue = Color(0xFF344CC8);
  static const brandIndigo = Color(0xFF1A2B97);
  static const brandLavender = Color(0xFFB39FFE);
  static const brandGold = Color(0xFFFEC502);
  static const brandSoft = Color(0xFFEEE9FF);
  static const blueSoft = Color(0xFFE4EAFF);
  static const goldSoft = Color(0xFFFFF1BC);

  /// Fondo tenue con un matiz del logo: evita el blanco plano de pantalla.
  static const surfaceBg = Color(0xFFF1F2FC);
  static const surface = Color(0xFFFAF9FE);

  /// Las tarjetas dejan pasar un poco del fondo para suavizar el blanco.
  static const surfaceCard = Color(0xD9FFFFFF);
  static const surfaceSunken = Color(0xFFEAEAF7);
  static const border = Color(0xFFDCDAEC);

  /// Sombra difusa y de poco peso para separar tarjetas sin marcarlas.
  static const cardShadow = Color(0x14312B6B);

  /// Matices por sección: siempre acompañados de texto e icono.
  static const agendaSoft = Color(0xFFEDE6FF);
  static const healthSoft = Color(0xFFDFF3EC);
  static const photosSoft = Color(0xFFFFEEDC);
  static const joySoft = Color(0xFFFFF1BC);

  /// Ánimo del día: el color acompaña al emoji y al texto, nunca va solo.
  static const moodGood = Color(0xFFDDF3E3);
  static const moodSoSo = Color(0xFFFDEFCF);
  static const moodBad = Color(0xFFFBE2DE);
  static const heart = Color(0xFFD33B4B);
  static Color heartFor(Brightness brightness) =>
      brightness == Brightness.dark ? const Color(0xFFFF8A99) : heart;
  static const textPrimary = Color(0xFF202642);
  static const textSecondary = Color(0xFF555D73);
  static const ok600 = Color(0xFF247A4A);
  static const ok100 = Color(0xFFE1F4E7);
  static const warn500 = Color(0xFFE9A23B);
  static const warn100 = Color(0xFFFCEFD1);
  static const attention600 = Color(0xFFC8362B);
  static const attention100 = Color(0xFFFADCD8);
}

enum SectionTone {
  chat,
  agenda,
  health,
  photos,
  joy,
  circle,
  caregivers,
  assistant,
  news,
  good,
  neutral,
  bad;

  Color accent(BuildContext context, {Color? on}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final base = on ?? background(context);
    final color = switch (this) {
      chat => dark ? const Color(0xFF9FD8FF) : const Color(0xFF175B91),
      agenda => dark ? const Color(0xFFD8BEFF) : const Color(0xFF623A96),
      health => dark ? const Color(0xFF91E4D7) : const Color(0xFF126359),
      photos => dark ? const Color(0xFFFFBD91) : const Color(0xFF8D4215),
      joy => dark ? const Color(0xFFFFDA81) : const Color(0xFF765308),
      circle => dark ? const Color(0xFFB7C5FF) : const Color(0xFF3D4C99),
      caregivers => dark ? const Color(0xFFF5ADE4) : const Color(0xFF84306F),
      assistant => dark ? const Color(0xFFD1C6FF) : const Color(0xFF5141A1),
      news => dark ? const Color(0xFF92DFE1) : const Color(0xFF145D65),
      good || neutral || bad => scheme.onSurface,
    };
    return readableOn(color, base);
  }

  static Color readableOn(Color preferred, Color background) {
    final value = background.computeLuminance();
    final foreground = preferred.computeLuminance();
    final ratio = foreground > value
        ? (foreground + .05) / (value + .05)
        : (value + .05) / (foreground + .05);
    if (ratio >= 4.5) return preferred;
    return value > .179 ? Colors.black : Colors.white;
  }

  Color tint(BuildContext context) => resolve(Theme.of(context).colorScheme);

  /// Matiz más marcado, para lo elegido o lo propio sobre el fondo del apartado.
  Color strongTint(BuildContext context) {
    final base = tint(context);
    return Color.alphaBlend(
        accent(context, on: base).withValues(alpha: .14), base);
  }

  Color background(BuildContext context) {
    final theme = Theme.of(context);
    return Color.alphaBlend(
      resolve(theme.colorScheme)
          .withValues(alpha: theme.brightness == Brightness.dark ? .6 : .88),
      theme.scaffoldBackgroundColor,
    );
  }

  Color resolve(ColorScheme scheme) {
    final (light, dark) = switch (this) {
      chat => (scheme.primaryContainer, scheme.primary),
      agenda => (AppColors.agendaSoft, const Color(0xFFA78BE8)),
      health => (AppColors.healthSoft, const Color(0xFF68C6AA)),
      photos => (AppColors.photosSoft, const Color(0xFFE5A06B)),
      joy => (AppColors.joySoft, const Color(0xFFE8C05E)),
      circle => (const Color(0xFFE3E8FC), const Color(0xFFAABBF9)),
      caregivers => (const Color(0xFFF5E0F1), const Color(0xFFF0A9DF)),
      assistant => (const Color(0xFFE4E2FF), const Color(0xFFC3B6FF)),
      news => (const Color(0xFFDCEDEA), const Color(0xFF7CD8D1)),
      good => (AppColors.moodGood, const Color(0xFF7AD699)),
      neutral => (AppColors.moodSoSo, const Color(0xFFEAC46B)),
      bad => (AppColors.moodBad, const Color(0xFFF39D97)),
    };
    return scheme.brightness == Brightness.dark
        ? Color.alphaBlend(dark.withValues(alpha: .17), scheme.surface)
        : light;
  }
}
