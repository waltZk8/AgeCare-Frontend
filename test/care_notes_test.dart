import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/features/care_notes/care_notes_screen.dart';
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
      role: RoleType.caregiver);
  testWidgets('H recupera listado sin mantener un error de consulta anterior',
      (t) async {
    var fail = false;
    await mount(t, const CareNotesScreen(patientId: 'qa'), (request) {
      if (fail) return 503;
      return {
        'items': [
          {
            'kind': 'handover',
            'body': 'Registro conservado QA',
            'author': 'Cuenta QA',
            'occurred_at': '2026-12-02T12:00:00Z'
          }
        ],
        'has_more': false
      };
    }, overrides: [
      patientDetailProvider('qa').overrideWith((_) async => patient)
    ]);
    final refresh = find.text('Actualizar registros');
    await t.ensureVisible(refresh);
    await t.pumpAndSettle();
    fail = true;
    await t.tap(refresh);
    await t.pumpAndSettle();
    expect(find.textContaining('No pudimos confirmar'), findsOneWidget);
    await t.ensureVisible(find.text('Registro conservado QA'));
    await t.pumpAndSettle();
    expect(find.text('Registro conservado QA'), findsOneWidget);
    fail = false;
    await t.ensureVisible(refresh);
    await t.pumpAndSettle();
    await t.tap(refresh);
    await t.pumpAndSettle();
    expect(find.textContaining('No pudimos confirmar'), findsNothing);
    await t.ensureVisible(find.text('Registro conservado QA'));
    await t.pumpAndSettle();
    expect(find.text('Registro conservado QA'), findsOneWidget);
  });
  testWidgets(
      'H relevo conserva texto e identificador si falla y luego se registra con autor',
      (t) async {
    final posts = <Map<String, dynamic>>[];
    var failed = false;
    await mount(t, const CareNotesScreen(patientId: 'qa'), (request) {
      if (request.method == 'POST') {
        posts.add(Map<String, dynamic>.from(request.data as Map));
        if (!failed) {
          failed = true;
          return 503;
        }
        return {'id': 'note'};
      }
      return {
        'items': posts.length < 2
            ? []
            : [
                {
                  'kind': 'handover',
                  'body': 'Nota QA de relevo',
                  'author': 'Cuenta QA',
                  'occurred_at': '2026-12-02T12:00:00Z'
                }
              ],
        'has_more': false
      };
    }, overrides: [
      patientDetailProvider('qa').overrideWith((_) async => patient)
    ]);
    await t.enterText(
        find.byKey(const Key('care-note-body')), 'Nota QA de relevo');
    await t.ensureVisible(find.text('Guardar nota'));
    await t.pumpAndSettle();
    await t.tap(find.text('Guardar nota'));
    await t.pumpAndSettle();
    expect(
        t
            .widget<TextField>(find.byKey(const Key('care-note-body')))
            .controller!
            .text,
        'Nota QA de relevo');
    await t.ensureVisible(find.text('Reintentar el mismo envío'));
    await t.pumpAndSettle();
    await t.tap(find.text('Reintentar el mismo envío'));
    await t.pumpAndSettle();
    expect(posts, hasLength(2));
    expect(posts[1], posts[0]);
    expect(
        t
            .widget<TextField>(find.byKey(const Key('care-note-body')))
            .controller!
            .text,
        isEmpty);
    final author = find.text('Autor: Cuenta QA');
    await t.ensureVisible(author);
    await t.pumpAndSettle();
    expect(author, findsOneWidget);
  });
  testWidgets('H adulto mayor no abre registros del equipo', (t) async {
    var requests = 0;
    final elder = PatientModel(
        id: 'qa',
        fullName: 'QA',
        birthDate: DateTime(1950),
        role: RoleType.elder);
    await mount(t, const CareNotesScreen(patientId: 'qa'), (request) {
      requests++;
      return {'items': []};
    }, overrides: [
      patientDetailProvider('qa').overrideWith((_) async => elder)
    ]);
    expect(requests, 0);
    expect(find.text('Guardar nota'), findsNothing);
  });
}
