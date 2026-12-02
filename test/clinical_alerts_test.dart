import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/features/medications/dose_alerts_screen.dart';
import 'package:agecare_app/features/notifications/help_response_screen.dart';
import 'package:agecare_app/features/patients/domain/patient_model.dart';
import 'package:agecare_app/features/patients/presentation/providers/patients_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'console_integration_test.dart' show mount;

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;
  final patient = PatientModel(
      id: 'qa',
      fullName: 'QA',
      birthDate: DateTime(1950),
      role: RoleType.caregiver);
  final overrides = [
    patientDetailProvider('qa').overrideWith((_) async => patient)
  ];
  testWidgets(
      'I umbrales conservan valores tras falla y se guardan al reintentar',
      (t) async {
    final puts = <Map<String, dynamic>>[];
    await mount(t, const DoseAlertsScreen(patientId: 'qa'), (r) {
      if (r.method == 'PUT') {
        puts.add(Map<String, dynamic>.from(r.data as Map));
        return puts.length == 1 ? 503 : {'clinical_verified': false};
      }
      if (r.path.endsWith('vital-thresholds')) {
        return {
          'heart_min': 60,
          'heart_max': 100,
          'spo2_min': 95,
          'spo2_max': 100,
          'can_edit': true
        };
      }
      return {'items': [], 'has_more': false};
    }, overrides: overrides);
    await t.tap(find.text('Configurar umbrales de vitales'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('heart_max')), '110');
    await t.tap(find.text('Guardar umbrales'));
    await t.pumpAndSettle();
    expect(find.textContaining('No pudimos guardar'), findsOneWidget);
    expect(
        t
            .widget<TextField>(find.byKey(const Key('heart_max')))
            .controller!
            .text,
        '110');
    await t.tap(find.text('Guardar umbrales'));
    await t.pumpAndSettle();
    expect(puts, hasLength(2));
    expect(puts[0], puts[1]);
    expect(find.text('Umbrales del círculo'), findsNothing);
  });
  testWidgets('I caída simulada abre el flujo existente Voy a atender',
      (t) async {
    var attended = false;
    final router = GoRouter(routes: [
      GoRoute(
          path: '/',
          builder: (_, __) => const DoseAlertsScreen(patientId: 'qa')),
      GoRoute(
          path: '/help/respond/:id',
          builder: (_, s) => HelpResponseScreen(
              alert: s.pathParameters['id']!,
              patient: s.uri.queryParameters['circle']))
    ]);
    addTearDown(router.dispose);
    await mount(t, MaterialApp.router(routerConfig: router), (r) {
      if (r.path.startsWith('/help-alerts/')) {
        if (r.method == 'POST') attended = true;
        return {
          'state': attended ? 'attended' : 'pending',
          'attended_by': null,
          'devices_accepted': 0,
          'patient_id': 'qa',
          'by_me': attended,
          'can_respond': !attended,
          'simulation': true
        };
      }
      return {
        'items': [
          {
            'id': 'fall',
            'kind': 'fall',
            'source': 'wearable',
            'help_id': 'help-qa',
            'attended_at': attended ? '2026-12-02T12:00:00Z' : null
          }
        ],
        'has_more': false
      };
    }, overrides: overrides);
    expect(find.textContaining('SIMULACIÓN'), findsOneWidget);
    await t.ensureVisible(find.text('Voy a atender · simulación'));
    await t.pumpAndSettle();
    await t.tap(find.text('Voy a atender · simulación'));
    await t.pumpAndSettle();
    expect(find.textContaining('SIMULACIÓN de caída'), findsOneWidget);
    await t.tap(find.text('Voy a atender'));
    await t.pumpAndSettle();
    expect(attended, isTrue);
    expect(find.text('Tu respuesta quedó registrada.'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Alerta atendida'), findsOneWidget);
    expect(find.text('Voy a atender · simulación'), findsNothing);
  });
  testWidgets('I simulación sin confirmar reutiliza el mismo evento',
      (t) async {
    final posts = <Map<String, dynamic>>[];
    await mount(t, const DoseAlertsScreen(patientId: 'qa'), (r) {
      if (r.method == 'POST') {
        posts.add(Map<String, dynamic>.from(r.data as Map));
        return posts.length == 1 ? 503 : {'id': 'fall', 'help_id': 'help-qa'};
      }
      return {'items': [], 'has_more': false, 'can_simulate_fall': true};
    }, overrides: overrides);
    await t.tap(find.text('Simular caída'));
    await t.pumpAndSettle();
    await t.tap(find.text('Enviar simulación'));
    await t.pumpAndSettle();
    await t.tap(find.text('Reintentar la misma simulación'));
    await t.pumpAndSettle();
    await t.tap(find.text('Enviar simulación'));
    await t.pumpAndSettle();
    expect(posts, hasLength(2));
    expect(posts[0], posts[1]);
  });
}
