import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/features/medications/dose_alerts_screen.dart';
import 'package:agecare_app/features/patients/domain/patient_model.dart';
import 'package:agecare_app/features/patients/presentation/providers/patients_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'console_integration_test.dart' show mount;

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;
  final patient = PatientModel(
      id: 'qa',
      fullName: 'QA',
      birthDate: DateTime(1950),
      role: RoleType.family);
  Map<String, dynamic> row({bool attended = false}) => {
        'id': 'alert',
        'name': 'Medicamento ficticio QA',
        'scheduled_at': '2026-12-02T12:00:00Z',
        'dose_status': 'pending',
        'attended_at': attended ? '2026-12-02T14:00:00Z' : null
      };
  testWidgets('G atender una alerta no confirma ni modifica la toma',
      (t) async {
    var attended = false;
    var posts = 0;
    await mount(t, const DoseAlertsScreen(patientId: 'qa'), (request) {
      if (request.method == 'POST') {
        posts++;
        attended = true;
        return row(attended: true);
      }
      return {
        'items': [row(attended: attended)],
        'has_more': false
      };
    }, overrides: [
      patientDetailProvider('qa').overrideWith((_) async => patient)
    ]);
    expect(
        find.textContaining('Sin confirmación no significa'), findsOneWidget);
    await t.ensureVisible(find.text('Atender alerta'));
    await t.pumpAndSettle();
    await t.tap(find.text('Atender alerta'));
    await t.pumpAndSettle();
    expect(
        find.textContaining('No confirma una administración'), findsOneWidget);
    await t.tap(find.text('Marcar como atendida'));
    await t.pumpAndSettle();
    expect(posts, 1);
    expect(find.text('Alerta atendida'), findsOneWidget);
    expect(find.text('Estado actual de la toma: Sin confirmación'),
        findsOneWidget);
  });
  testWidgets(
      'G una falla pasajera conserva las alertas y una denegación las retira',
      (t) async {
    var status = 200;
    await mount(
        t,
        const DoseAlertsScreen(patientId: 'qa'),
        (request) => status == 200
            ? {
                'items': [row()],
                'has_more': false
              }
            : status,
        overrides: [
          patientDetailProvider('qa').overrideWith((_) async => patient)
        ]);
    status = 503;
    await t.tap(find.text('Actualizar alertas'));
    await t.pumpAndSettle();
    expect(find.textContaining('Medicamento ficticio QA'), findsOneWidget);
    expect(find.byKey(const Key('dose-alert-error')), findsOneWidget);
    status = 403;
    await t.tap(find.text('Actualizar alertas'));
    await t.pumpAndSettle();
    expect(find.textContaining('Medicamento ficticio QA'), findsNothing);
    expect(find.text('Atender alerta'), findsNothing);
  });
  testWidgets('G adulto mayor no consulta ni administra el listado', (t) async {
    var requests = 0;
    final elder = PatientModel(
        id: 'qa',
        fullName: 'QA',
        birthDate: DateTime(1950),
        role: RoleType.elder);
    await mount(t, const DoseAlertsScreen(patientId: 'qa'), (request) {
      requests++;
      return {'items': []};
    }, overrides: [
      patientDetailProvider('qa').overrideWith((_) async => elder)
    ]);
    expect(requests, 0);
    expect(find.textContaining('Tu rol no administra'), findsOneWidget);
  });
}
