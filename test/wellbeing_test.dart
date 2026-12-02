import 'package:agecare_app/features/patients/presentation/screens/wellbeing_today.dart';
import 'package:agecare_app/features/patients/domain/patient_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;
  final patients = [
    for (final id in ['uno', 'dos'])
      PatientModel(id: id, fullName: 'Paciente $id', birthDate: DateTime(1950))
  ];
  testWidgets(
      'J selector cambia semáforo sin mezclar pacientes y muestra motivo',
      (t) async {
    await t.pumpWidget(ProviderScope(
        overrides: [
          wellbeingProvider('uno').overrideWith((_) async => {
                'state': 'green',
                'reasons': ['Motivo uno'],
                'date': '2026-12-02'
              }),
          wellbeingProvider('dos').overrideWith((_) async => {
                'state': 'red',
                'reasons': ['Motivo dos'],
                'date': '2026-12-02'
              })
        ],
        child: MaterialApp(
            home: Scaffold(body: WellbeingToday(patients: patients)))));
    await t.pumpAndSettle();
    expect(find.text('Verde'), findsOneWidget);
    expect(find.textContaining('no reemplaza atención médica'), findsOneWidget);
    await t.tap(find.byType(DropdownButtonFormField<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('Paciente dos').last);
    await t.pumpAndSettle();
    expect(find.text('Rojo'), findsOneWidget);
    expect(find.text('Motivo dos'), findsOneWidget);
    expect(find.text('Motivo uno'), findsNothing);
    expect(find.text('Verde'), findsNothing);
  });
  testWidgets('J error no se presenta como verde y ofrece reintento',
      (t) async {
    await t.pumpWidget(ProviderScope(
        overrides: [
          wellbeingProvider('uno')
              .overrideWith((_) async => throw StateError('offline'))
        ],
        child: MaterialApp(
            home: Scaffold(body: WellbeingToday(patients: [patients.first])))));
    await t.pumpAndSettle();
    expect(find.textContaining('Estado no disponible'), findsOneWidget);
    expect(find.text('Verde'), findsNothing);
    expect(find.text('Actualizar bienestar'), findsOneWidget);
  });
}
