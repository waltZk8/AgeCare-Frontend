import 'package:agecare_app/features/controls/presentation/controls_panel.dart';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:agecare_app/main.dart';
import 'package:agecare_app/core/config/app_config.dart';
import 'package:agecare_app/core/storage/token_storage.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (const bool.fromEnvironment('MOBILE_QA')) {
    final startedAt = DateTime.now().toUtc().toIso8601String();
    final result =
        File('${Directory.systemTemp.path}/agecare-controls-result.json');
    binding.allTestsPassed.future.then((passed) async {
      await result.writeAsString(
          jsonEncode({
            'passed': passed,
            'started_at': startedAt,
            'finished_at': DateTime.now().toUtc().toIso8601String(),
            'failures': binding.failureMethodsDetails
                .map((failure) => failure.toString())
                .toList()
          }),
          flush: true);
    });
  }

  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    final until = DateTime.now().add(const Duration(seconds: 35));
    while (DateTime.now().isBefore(until)) {
      await tester.pump(const Duration(milliseconds: 200));
      final exception = tester.takeException();
      if (exception != null) throw exception;
      if (finder.evaluate().isNotEmpty) return;
    }
    fail('No apareció el elemento esperado: $finder');
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    final deadline = DateTime.now().add(const Duration(seconds: 35));
    while (DateTime.now().isBefore(deadline)) {
      if (finder.evaluate().isNotEmpty) {
        final widget = tester.widget(finder);
        final disabled =
            (widget is ButtonStyleButton && widget.onPressed == null) ||
                (widget is IconButton && widget.onPressed == null);
        if (!disabled) break;
      }
      await tester.pump(const Duration(milliseconds: 200));
      final error = tester.takeException();
      if (error != null) throw error;
    }
    await tester.pump(const Duration(milliseconds: 400));
    await Scrollable.ensureVisible(tester.element(finder), alignment: .5);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(finder);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> login(WidgetTester tester, String role) async {
    await waitFor(tester, find.byKey(const Key('login-email')));
    await tester.enterText(
        find.byKey(const Key('login-email')), '$role.qa@example.com');
    await tester.enterText(
        find.byKey(const Key('login-password')), 'AgeCareTest123!');
    await tap(tester, find.byKey(const Key('login-submit')));
    await waitFor(
        tester,
        find.text(role == 'elder'
            ? '¡Hola, QA móvil elder!'
            : 'Hola, QA móvil $role'));
    if (role != 'elder') await waitFor(tester, find.text('Persona móvil QA'));
  }

  Future<void> logout(WidgetTester tester) async {
    await tap(tester, find.byTooltip('Mi cuenta'));
    await waitFor(tester, find.byKey(const Key('logout')));
    await tap(tester, find.byKey(const Key('logout')));
    await waitFor(tester, find.byKey(const Key('login-email')));
  }

  Future<void> ready(WidgetTester tester) async {
    final until = DateTime.now().add(const Duration(seconds: 35));
    while ((find.byType(LinearProgressIndicator).evaluate().isNotEmpty ||
            find.byType(ControlForm).evaluate().isNotEmpty) &&
        DateTime.now().isBefore(until)) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(ControlForm), findsNothing);
    final list = find.byType(Scrollable).first;
    tester.state<ScrollableState>(list).position.jumpTo(0);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> openHealth(WidgetTester tester) async {
    if (find.text('Persona móvil QA').evaluate().isNotEmpty) {
      await tap(tester, find.text('Persona móvil QA'));
    }
    await tap(tester, find.byKey(const Key('circle-tab-health')));
    await waitFor(tester, find.text('Salud y controles'));
    await ready(tester);
  }

  Future<void> see(WidgetTester tester, String text) async {
    await ready(tester);
    await tester.scrollUntilVisible(find.text(text), 180,
        scrollable: find.byType(Scrollable).first, maxScrolls: 70);
    await Scrollable.ensureVisible(tester.element(find.text(text)),
        alignment: .4);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> notes(WidgetTester tester, String text) async {
    await waitFor(tester, find.byKey(const Key('control-save')));
    await tester.scrollUntilVisible(find.byKey(const Key('control-notes')), 140,
        scrollable: find.byType(Scrollable).first);
    await tester.enterText(find.byKey(const Key('control-notes')), text);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> leave(WidgetTester tester) async {
    await tap(tester, find.byTooltip('Mis círculos'));
    await waitFor(tester, find.byTooltip('Mi cuenta'));
    await logout(tester);
  }

  testWidgets(
      'Salud Android respeta cuatro perfiles conflicto y retiro de acceso',
      (tester) async {
    expect(AppConfig.apiBaseUrl, 'http://10.0.2.2:8741');
    expect(const bool.fromEnvironment('MOBILE_QA'), true);
    final storage = TokenStorage();
    await storage.clear();
    final web = Dio(BaseOptions(baseUrl: '${AppConfig.apiBaseUrl}/api/v1'));
    final token = (await web.post('/auth/login', data: {
      'email': 'family.qa@example.com',
      'password': 'AgeCareTest123!'
    }))
        .data;
    web.options.headers['Authorization'] = 'Bearer ${token['access_token']}';
    final patients = (await web.get('/patients')).data['items'] as List;
    final id = patients
        .firstWhere((p) => p['full_name'] == 'Persona móvil QA')['patient_id'];
    final private = patients
        .firstWhere((p) => p['full_name'] == 'Ficha privada QA')['patient_id'];
    final tag = DateTime.now().millisecondsSinceEpoch.toString();
    final initial = 'Control Android QA $tag',
        updated = 'Control actualizado QA $tag',
        external = 'Cambio simultáneo QA $tag';
    await tester
        .pumpWidget(ProviderScope(key: UniqueKey(), child: const AgeCareApp()));
    await login(tester, 'family');
    await openHealth(tester);
    await tap(tester, find.byKey(const Key('control-create')));
    await tap(tester, find.byKey(const Key('control-save')));
    await tester.pump(const Duration(milliseconds: 300));
    // El formulario inválido permanece abierto y no escribe al servidor.
    expect(find.byType(ControlForm), findsOneWidget);
    await notes(tester, initial);
    await tap(tester, find.byKey(const Key('control-save')));
    await see(tester, initial);
    final rows =
        (await web.get('/patients/$id/controls')).data['items'] as List;
    var control = rows.firstWhere((r) => r['notes'] == initial);
    final cid = control['control_id'];
    await tap(tester, find.byKey(Key('control-edit-$cid')));
    await notes(tester, updated);
    await web.patch('/patients/$id/controls/$cid', data: {
      'control_date': control['control_date'],
      'notes': external,
      'version': control['version']
    });
    await tap(tester, find.byKey(const Key('control-save')));
    await waitFor(
        tester,
        find.text(
            'Otra persona modificó este control. Actualiza el listado antes de editarlo.'));
    expect(
        tester
            .widget<ElevatedButton>(find.byKey(const Key('control-save')))
            .onPressed,
        isNull);
    await tap(tester, find.byKey(const Key('control-close')));
    await tap(tester, find.text('Revisar listado'));
    await see(tester, external);
    await tap(tester, find.byKey(Key('control-edit-$cid')));
    await notes(tester, updated);
    await tap(tester, find.byKey(const Key('control-save')));
    await see(tester, updated);
    await leave(tester);

    await login(tester, 'caregiver');
    await openHealth(tester);
    await see(tester, updated);
    await tap(tester, find.byKey(Key('control-edit-$cid')));
    await notes(tester, 'Cuidador QA $tag');
    await tap(tester, find.byKey(const Key('control-save')));
    await see(tester, 'Cuidador QA $tag');
    // Archivar solo la ficha ficticia y restaurar aun si falla la aserción.
    await tap(tester, find.byKey(Key('control-edit-$cid')));
    await notes(tester, 'Borrador privado $tag');
    final version = (await web.get('/patients/$id')).data['version'];
    final archived =
        (await web.post('/patients/$id/archive', data: {'version': version}))
            .data;
    try {
      await tap(tester, find.byKey(const Key('control-save')));
      await waitFor(tester,
          find.text('Este círculo ya no está disponible para tu cuenta.'));
      expect(find.byType(ControlForm), findsNothing);
      expect(find.text('Borrador privado $tag'), findsNothing);
      expect(find.byKey(const Key('circle-tab-health')), findsNothing);
    } finally {
      await web.post('/patients/$id/restore',
          data: {'version': archived['version']});
    }
    await tap(tester, find.text('Volver y actualizar círculos'));
    await waitFor(tester, find.byTooltip('Mi cuenta'));
    await logout(tester);

    await login(tester, 'doctor');
    await openHealth(tester);
    await see(tester, 'Cuidador QA $tag');
    await tap(tester, find.byKey(Key('control-edit-$cid')));
    await notes(tester, 'Médico QA $tag');
    await tap(tester, find.byKey(const Key('control-save')));
    await see(tester, 'Médico QA $tag');
    await leave(tester);

    await login(tester, 'elder');
    await openHealth(tester);
    await see(tester, 'Médico QA $tag');
    expect(find.byKey(const Key('control-create')), findsNothing);
    expect(find.byKey(Key('control-edit-$cid')), findsNothing);
    final guarded = Dio(BaseOptions(
        baseUrl: '${AppConfig.apiBaseUrl}/api/v1',
        headers: {'Authorization': 'Bearer ${await storage.accessToken}'},
        validateStatus: (s) => s != null && s < 500));
    expect(
        (await guarded.post('/patients/$id/controls',
                data: {'control_date': '2026-11-04', 'notes': 'No permitido'}))
            .statusCode,
        403);
    expect(
        (await guarded.patch('/patients/$id/controls/$cid', data: {
          'control_date': '2026-11-04',
          'notes': 'No permitido',
          'version': 1
        }))
            .statusCode,
        403);
    expect((await guarded.get('/patients/$private/controls')).statusCode, 403);
    guarded.close();
    await leave(tester);
    await web
        .post('/auth/logout', data: {'refresh_token': token['refresh_token']});
    web.close();
  }, timeout: const Timeout(Duration(minutes: 5)));
}
