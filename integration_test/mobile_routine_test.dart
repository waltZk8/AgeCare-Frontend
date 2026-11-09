import 'package:agecare_app/features/routine/presentation/activity_form.dart';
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
        File('${Directory.systemTemp.path}/agecare-routine-result.json');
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

  Future<void> openAgenda(WidgetTester tester) async {
    if (find.text('Persona móvil QA').evaluate().isNotEmpty) {
      await tap(tester, find.text('Persona móvil QA'));
    }
    await tap(tester, find.byKey(const Key('circle-tab-agenda')));
    await waitFor(tester, find.text('Agenda del círculo'));
  }

  Future<void> agendaReady(WidgetTester tester) async {
    final deadline = DateTime.now().add(const Duration(seconds: 35));
    while (find.byType(ActivityForm).evaluate().isNotEmpty &&
        DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(ActivityForm), findsNothing);
    final list = find.byType(Scrollable).first;
    tester.state<ScrollableState>(list).position.jumpTo(0);
    await tester.pump(const Duration(milliseconds: 200));
    while (find.byType(LinearProgressIndicator).evaluate().isNotEmpty &&
        DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> scrollToText(WidgetTester tester, String text) async {
    await agendaReady(tester);
    await tester.scrollUntilVisible(find.text(text), 220,
        scrollable: find.byType(Scrollable).first, maxScrolls: 50);
    await tester.pump(const Duration(milliseconds: 150));
    await Scrollable.ensureVisible(tester.element(find.text(text)),
        alignment: .35);
    await tester.pump(const Duration(milliseconds: 150));
  }

  Future<void> checkStatus(
      WidgetTester tester, String id, String title, String status) async {
    await scrollToText(tester, title);
    await waitFor(
        tester,
        find.descendant(
            of: find.byKey(Key('activity-$id')), matching: find.text(status)));
  }

  Future<void> createInUI(WidgetTester tester, String title) async {
    await agendaReady(tester);
    await tap(tester, find.byKey(const Key('agenda-create')));
    await waitFor(tester, find.byKey(const Key('activity-title')));
    await tester.enterText(find.byKey(const Key('activity-title')), title);
    await tester.enterText(
        find.byKey(const Key('activity-notes')), 'Solo datos ficticios de QA');
    await tap(tester, find.byKey(const Key('activity-save')));
    await scrollToText(tester, title);
  }

  Future<void> exitCircle(WidgetTester tester) async {
    await tap(tester, find.byTooltip('Mis círculos'));
    await waitFor(tester, find.byTooltip('Mi cuenta'));
    await logout(tester);
  }

  testWidgets(
      'Agenda Android crea edita resuelve conflictos y respeta cuatro perfiles',
      (tester) async {
    expect(AppConfig.apiBaseUrl, 'http://10.0.2.2:8741');
    expect(const bool.fromEnvironment('MOBILE_QA'), true);
    final storage = TokenStorage();
    await storage.clear();
    // Sesión adicional representa una edición desde otra pantalla, sin tocar producción.
    final web = Dio(BaseOptions(baseUrl: '${AppConfig.apiBaseUrl}/api/v1'));
    final token = (await web.post('/auth/login', data: {
      'email': 'family.qa@example.com',
      'password': 'AgeCareTest123!'
    }))
        .data;
    web.options.headers['Authorization'] = 'Bearer ${token['access_token']}';
    final patients = (await web.get('/patients')).data['items'] as List;
    final shared =
        patients.firstWhere((p) => p['full_name'] == 'Persona móvil QA');
    final private =
        patients.firstWhere((p) => p['full_name'] == 'Ficha privada QA');
    final id = shared['patient_id'];
    final today =
        (await web.get('/patients/$id/activities')).data['date'] as String;
    final next = DateTime.parse(today).add(const Duration(days: 1));
    final tomorrow =
        '${next.year}-${next.month.toString().padLeft(2, '0')}-${next.day.toString().padLeft(2, '0')}';
    final tag = DateTime.now().millisecondsSinceEpoch.toString();
    final title = 'Paseo QA $tag',
        updated = 'Paseo actualizado $tag',
        other = 'Marca familiar $tag';
    await tester
        .pumpWidget(ProviderScope(key: UniqueKey(), child: const AgeCareApp()));
    await login(tester, 'family');
    await openAgenda(tester);
    await waitFor(tester, find.byKey(const Key('agenda-create')));
    await agendaReady(tester);
    await tap(tester, find.byKey(const Key('agenda-next-day')));
    await waitFor(tester, find.byKey(const Key('agenda-create')));
    await createInUI(tester, title);
    final saved = (await web
            .get('/patients/$id/activities', queryParameters: {'on': tomorrow}))
        .data;
    var activity =
        (saved['items'] as List).firstWhere((a) => a['title'] == title);
    final activityId = activity['activity_id'];
    expect(activity['activity_time'], '09:00');
    expect(activity['activity_date'], tomorrow);
    expect(saved['timezone'], 'America/Santiago');
    await agendaReady(tester);
    await tap(tester, find.byKey(const Key('agenda-today')));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(title), findsNothing);
    await agendaReady(tester);
    await tap(tester, find.byKey(const Key('agenda-next-day')));
    await scrollToText(tester, title);
    await tap(tester, find.byKey(Key('activity-edit-$activityId')));
    await tester.enterText(
        find.byKey(const Key('activity-title')), 'Cambio Android $tag');
    await web.patch('/patients/$id/activities/$activityId', data: {
      'title': 'Cambio web $tag',
      'notes': 'Editado en otra pantalla',
      'activity_date': tomorrow,
      'activity_time': '09:00',
      'version': activity['version']
    });
    await tap(tester, find.byKey(const Key('activity-save')));
    await waitFor(
        tester,
        find.text(
            'Otra persona cambió esta actividad. Actualiza la rutina antes de continuar.'));
    expect(
        tester
            .widget<ElevatedButton>(find.byKey(const Key('activity-save')))
            .onPressed,
        isNull);
    await tap(tester, find.byKey(const Key('agenda-close-form')));
    await waitFor(tester, find.text('Descartar borrador'));
    await tap(tester, find.text('Descartar borrador'));
    await scrollToText(tester, 'Cambio web $tag');
    await tap(tester, find.byKey(Key('activity-edit-$activityId')));
    await tester.enterText(find.byKey(const Key('activity-title')), updated);
    await tap(tester, find.byKey(const Key('activity-save')));
    await scrollToText(tester, updated);
    await tap(tester, find.byKey(Key('activity-status-$activityId')));
    await checkStatus(tester, activityId, updated, 'Realizada');
    expect(
        tester
            .widget<TextButton>(find.byKey(Key('activity-edit-$activityId')))
            .onPressed,
        isNull);
    await tap(tester, find.byKey(Key('activity-status-$activityId')));
    await checkStatus(tester, activityId, updated, 'Pendiente');
    await createInUI(tester, other);
    final rows = (await web
            .get('/patients/$id/activities', queryParameters: {'on': tomorrow}))
        .data['items'] as List;
    final otherId = rows.firstWhere((a) => a['title'] == other)['activity_id'];
    await tap(tester, find.byKey(Key('activity-status-$otherId')));
    await checkStatus(tester, otherId, other, 'Realizada');
    await exitCircle(tester);

    await login(tester, 'caregiver');
    await openAgenda(tester);
    await waitFor(tester, find.byKey(const Key('agenda-create')));
    await agendaReady(tester);
    await tap(tester, find.byKey(const Key('agenda-next-day')));
    await scrollToText(tester, updated);
    await tap(tester, find.byKey(Key('activity-edit-$activityId')));
    await tester.enterText(find.byKey(const Key('activity-notes')),
        'Revisión del cuidador QA $tag');
    await tap(tester, find.byKey(const Key('activity-save')));
    await scrollToText(tester, 'Revisión del cuidador QA $tag');
    // Una ficha archivada debe retirar también el formulario y su borrador.
    await tap(tester, find.byKey(Key('activity-edit-$activityId')));
    await tester.enterText(find.byKey(const Key('activity-notes')),
        'Borrador que debe desaparecer');
    final version = (await web.get('/patients/$id')).data['version'];
    final archived =
        (await web.post('/patients/$id/archive', data: {'version': version}))
            .data;
    try {
      await tap(tester, find.byKey(const Key('activity-save')));
      await waitFor(tester,
          find.text('Este círculo ya no está disponible para tu cuenta.'));
      expect(find.text('Borrador que debe desaparecer'), findsNothing);
      expect(find.byKey(const Key('activity-title')), findsNothing);
      expect(find.byKey(const Key('circle-tab-agenda')), findsNothing);
    } finally {
      await web.post('/patients/$id/restore',
          data: {'version': archived['version']});
    }
    await tap(tester, find.text('Volver y actualizar círculos'));
    await waitFor(tester, find.byTooltip('Mi cuenta'));
    await logout(tester);

    await login(tester, 'elder');
    await openAgenda(tester);
    await waitFor(tester, find.byKey(const Key('agenda-date')));
    await tester.pump(const Duration(seconds: 1));
    await agendaReady(tester);
    await tap(tester, find.byKey(const Key('agenda-next-day')));
    await scrollToText(tester, updated);
    expect(find.byKey(const Key('agenda-create')), findsNothing);
    expect(find.byKey(Key('activity-edit-$activityId')), findsNothing);
    expect(find.byKey(Key('activity-status-$otherId')), findsNothing);
    await tap(tester, find.byKey(Key('activity-status-$activityId')));
    await checkStatus(tester, activityId, updated, 'Realizada');
    await tap(tester, find.byKey(Key('activity-status-$activityId')));
    await checkStatus(tester, activityId, updated, 'Pendiente');
    final guarded = Dio(BaseOptions(
        baseUrl: '${AppConfig.apiBaseUrl}/api/v1',
        headers: {'Authorization': 'Bearer ${await storage.accessToken}'},
        validateStatus: (status) => status != null && status < 500));
    expect(
        (await guarded.get('/patients/${private['patient_id']}/activities'))
            .statusCode,
        403);
    expect(
        (await guarded.post('/patients/$id/activities', data: {
          'title': 'No permitido',
          'notes': '',
          'activity_date': tomorrow,
          'activity_time': '09:00',
          'client_id': 'bb506efb-2df3-4540-8f5e-07491b0f1247'
        }))
            .statusCode,
        403);
    guarded.close();
    await exitCircle(tester);

    await login(tester, 'doctor');
    await openAgenda(tester);
    await waitFor(
        tester,
        find.text(
            'Tu permiso en este círculo no permite usar la agenda. Puedes volver a Ficha o Chat.'));
    expect(find.byKey(const Key('agenda-create')), findsNothing);
    expect(find.byKey(const Key('circle-tab-chat')), findsOneWidget);
    await tap(tester, find.byKey(const Key('circle-tab-chat')));
    await waitFor(
        tester, find.text('Tu permiso en este círculo es de solo lectura.'));
    await exitCircle(tester);
    await web
        .post('/auth/logout', data: {'refresh_token': token['refresh_token']});
    web.close();
  }, timeout: const Timeout(Duration(minutes: 5)));
}
