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
  static const surfaceCard = Color(0xF2FFFFFF);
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
  good,
  neutral,
  bad;

  Color tint(BuildContext context) => resolve(Theme.of(context).colorScheme);

  Color background(BuildContext context) {
    final theme = Theme.of(context);
    return Color.alphaBlend(
      resolve(theme.colorScheme).withValues(alpha: .52),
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
      circle => (scheme.secondaryContainer, scheme.secondary),
      good => (AppColors.moodGood, const Color(0xFF7AD699)),
      neutral => (AppColors.moodSoSo, const Color(0xFFEAC46B)),
      bad => (AppColors.moodBad, const Color(0xFFF39D97)),
    };
    return scheme.brightness == Brightness.dark
        ? Color.alphaBlend(dark.withValues(alpha: .17), scheme.surface)
        : light;
  }
}
