import 'package:flutter/material.dart';
import 'package:agecare_app/core/utils/care_urgency.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/patients/presentation/screens/circle_overview.dart';

void main() {
  testWidgets('las tres tarjetas conservan hora, urgencia y fecha al 200%',
      (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(ProviderScope(
        overrides: [
          careClockProvider.overrideWithValue(DateTime.utc(2026, 11, 24, 15)),
          circleOverviewProvider('qa').overrideWith((_) async => {
                'date': '2026-11-24',
                'agenda_available': true,
                'activities': [
                  {'activity_time': '12:30', 'title': 'Actividad QA'}
                ],
                'doses': [
                  {
                    'time': '09:30',
                    'name': 'Registro QA',
                    'dose': 'Texto de prueba'
                  }
                ],
                'next_control': {'date': '2026-11-25', 'notes': 'Control QA'},
              }),
        ],
        child: MaterialApp(
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(2)),
                child: child!),
            home: const Scaffold(
                body: SingleChildScrollView(
                    child: CircleOverview(patientId: 'qa'))))));
    await t.pumpAndSettle();
    for (final label in ['Pronto · 12:30', 'Atrasado · 09:30', 'Mañana']) {
      final badge = find.text(label);
      await t.ensureVisible(badge);
      await t.pumpAndSettle();
      expect(badge.hitTestable(), findsOneWidget);
    }
    expect(t.takeException(), isNull);
  });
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
