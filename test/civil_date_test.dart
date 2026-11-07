import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/core/utils/civil_date.dart';

void main() {
  test('calendario: fin de mes, bisiesto y días de cambio horario', () {
    expect(shiftCivilDate('2026-09-05', 1), '2026-09-06');
    expect(shiftCivilDate('2026-04-05', -1), '2026-04-04');
    expect(shiftCivilDate('2028-02-28', 1), '2028-02-29');
    expect(shiftCivilDate('2026-12-31', 1), '2027-01-01');
  });
}
