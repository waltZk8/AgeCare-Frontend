import 'package:agecare_app/core/utils/care_urgency.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('la paleta conserva contraste WCAG al invertir fondo y texto', () {
    for (final state in CareUrgency.values) {
      final ratio = (state.fill.computeLuminance() + .05) /
          (state.ink.computeLuminance() + .05);
      expect(ratio, greaterThanOrEqualTo(4.5), reason: state.name);
    }
  });
  for (final brightness in Brightness.values) {
    testWidgets('estados de Santiago con texto al 200% en ${brightness.name}',
        (t) async {
      final now = DateTime.utc(2026, 11, 24, 2, 30); // 23 de noviembre, 23:30.
      for (final (date, time, done, medication, state, label) in [
        (
          '2026-11-23',
          '23:29',
          false,
          false,
          CareUrgency.late,
          'Atrasado · 23:29'
        ),
        (
          '2026-11-23',
          '23:29',
          false,
          true,
          CareUrgency.late,
          'Atrasado · 23:29'
        ),
        (
          '2026-11-24',
          '00:29',
          false,
          false,
          CareUrgency.soon,
          'Pronto · 00:29'
        ),
        (
          '2026-11-24',
          '00:30',
          false,
          false,
          CareUrgency.later,
          'Programado · 00:30'
        ),
        ('2026-11-23', '10:00', true, true, CareUrgency.done, 'Hecho'),
        ('2026-11-23', null, false, false, CareUrgency.late, 'Hoy'),
        ('2026-11-24', null, false, false, CareUrgency.late, 'Mañana'),
        ('2026-11-30', null, false, false, CareUrgency.soon, 'En 7 días'),
        ('2026-12-01', null, false, false, CareUrgency.later, 'En 8 días'),
      ]) {
        await t.pumpWidget(ProviderScope(
            overrides: [
              careClockProvider.overrideWithValue(now),
            ],
            child: MaterialApp(
                theme: ThemeData(brightness: brightness),
                home: Scaffold(
                    body: MediaQuery(
                        data: MediaQueryData(textScaler: TextScaler.linear(2)),
                        child: SizedBox(
                            width: 190,
                            child: CareTiming(
                                date: date,
                                time: time,
                                done: done,
                                medication: medication)))))));
        final text = t.widget<Text>(find.text(label));
        final icon = t.widget<Icon>(find.byIcon(state.icon));
        expect(icon.color, text.style!.color);
        expect(
            icon.color,
            ((brightness == Brightness.dark) !=
                    (medication && state == CareUrgency.late))
                ? state.fill
                : state.ink);
        expect(t.takeException(), isNull);
      }
    });
  }
}
