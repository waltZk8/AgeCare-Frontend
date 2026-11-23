/// Desplaza una fecha de calendario sin depender del huso horario del teléfono.
String shiftCivilDate(String iso, int days) {
  final value = DateTime.parse(iso);
  return DateTime.utc(value.year, value.month, value.day + days)
      .toIso8601String()
      .substring(0, 10);
}
