import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/patients/presentation/screens/circle_overview.dart';

void main() {
  testWidgets(
      'resumen usa registros recibidos y distingue ausencia de datos de éxito clínico',
      (t) async {
    await t.pumpWidget(ProviderScope(
        overrides: [
          circleOverviewProvider('qa').overrideWith((ref) async => {
                'date': '2026-11-06',
                'agenda_available': true,
                'activities': [
                  {'activity_time': '14:30', 'title': 'Actividad ficticia'}
                ],
                'doses': [],
                'next_control': null,
              })
        ],
        child: const MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(
                    child: CircleOverview(patientId: 'qa'))))));
    await t.pumpAndSettle();
    expect(find.text('14:30 · Actividad ficticia'), findsOneWidget);
    expect(find.text('No hay controles futuros registrados.'), findsOneWidget);
    expect(find.textContaining('programación disponible'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
