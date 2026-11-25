import 'package:agecare_app/features/medications/medications_panel.dart';
import 'package:agecare_app/core/reminders/reminder_service.dart';
import 'package:agecare_app/core/reminders/local_notices.dart';
import 'dart:convert';
import 'package:agecare_app/features/photos/photos_panel.dart';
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
        File('${Directory.systemTemp.path}/agecare-medications-result.json');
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
      if (finder.evaluate().length == 1) {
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
    expect(finder, findsOneWidget,
        reason: 'Esperar a que termine la transición de pantalla');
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
            find.byType(MedicationForm).evaluate().isNotEmpty) &&
        DateTime.now().isBefore(until)) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(MedicationForm), findsNothing);
    final list = find.byType(Scrollable).first;
    tester.state<ScrollableState>(list).position.jumpTo(0);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> openHealth(WidgetTester tester) async {
    await tap(tester, find.text('Persona móvil QA'));
    await tap(tester, find.byKey(const Key('circle-tab-health')));
    await waitFor(tester, find.text('Salud y controles'));
    await tap(tester, find.byKey(const Key('health-medications')));
    await waitFor(tester, find.byKey(const Key('med-plan-tab')));
    await ready(tester);
  }

  Future<void> see(WidgetTester tester, String text) async {
    await ready(tester);
    final deadline = DateTime.now().add(const Duration(seconds: 60));
    while (DateTime.now().isBefore(deadline)) {
      if (find.text(text).evaluate().isNotEmpty) {
        await Scrollable.ensureVisible(tester.element(find.text(text).first),
            alignment: .4);
        await tester.pump(const Duration(milliseconds: 300));
        return;
      }
      final scroll = find.byType(Scrollable).first;
      final position = tester.state<ScrollableState>(scroll).position;
      if (position.pixels >= position.maxScrollExtent - 1) {
        final next = find.byKey(const Key('med-page-next'));
        if (next.evaluate().isEmpty ||
            tester.widget<TextButton>(next).onPressed == null) {
          fail('Registro no encontrado en las páginas: $text');
        }
        await tap(tester, next);
        await ready(tester);
      } else {
        await tester.drag(scroll, const Offset(0, -420));
        await tester.pump(const Duration(milliseconds: 150));
      }
    }
    fail('Tiempo agotado buscando el registro paginado: $text');
  }

  Future<List<dynamic>> allDoses(Dio client, dynamic id) async {
    final rows = <dynamic>[];
    for (int page = 1; page <= 20; page++) {
      final data = (await client
              .get('/patients/$id/doses', queryParameters: {'page': page}))
          .data;
      rows.addAll(data['items'] as List);
      if (data['has_more'] != true) return rows;
    }
    fail('Demasiadas páginas de datos QA');
  }

  Future<void> leave(WidgetTester tester) async {
    await tap(tester, find.byTooltip('Mis círculos'));
    await waitFor(tester, find.byTooltip('Mi cuenta'));
    await logout(tester);
  }

  Future<void> enter(WidgetTester tester, String key, String text) async {
    await tester.scrollUntilVisible(find.byKey(Key(key)), 150,
        scrollable: find.byType(Scrollable).first, maxScrolls: 50);
    await tester.enterText(find.byKey(Key(key)), text);
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets(
      'Medicamentos Android creación edición permisos historial y fotos cuidador',
      (tester) async {
    expect(AppConfig.apiBaseUrl, 'http://10.0.2.2:8741');
    expect(const bool.fromEnvironment('MOBILE_QA'), true);
    await TokenStorage().clear();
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
    final name = 'Medicamento ficticio $tag';
    await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          photoPickerProvider.overrideWithValue(({destination}) async =>
              base64Decode(
                  'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFElEQVR4nGNUrG1nwAaYsIoOWgkA6UABNdrOqTwAAAAASUVORK5CYII='))
        ],
        child: const AgeCareApp()));
    await login(tester, 'family');
    await openHealth(tester);
    await waitFor(tester, find.byKey(const Key('med-create')));
    await tap(tester, find.byKey(const Key('med-create')));
    await enter(tester, 'med-name', name);
    await enter(tester, 'med-dose', 'Indicación QA, no administrar');
    await enter(tester, 'med-times', '00:01, 23:59');
    await tap(tester, find.byKey(const Key('med-save')));
    await see(tester, name);
    await tap(tester, find.byKey(const Key('health-vitals')));
    await waitFor(tester, find.byKey(const Key('vitals-simulate')));
    await tap(tester, find.byKey(const Key('vitals-simulate')));
    await waitFor(tester, find.textContaining('Muestras de prueba recibidas'));
    final latest = (await web.get('/patients/$id/vitals/latest')).data;
    expect(latest['spike_connected'], false);
    expect(latest['wellbeing_status'], isNull);
    expect((latest['items'] as List).length, 3);
    await tap(tester, find.byKey(const Key('health-medications')));
    await ready(tester);
    var plan =
        ((await web.get('/patients/$id/medications')).data['items'] as List)
            .firstWhere((p) => p['name'] == name);
    final mid = plan['medication_id'];
    await tap(tester, find.byKey(Key('med-edit-$mid')));
    await enter(tester, 'med-dose', 'Borrador Android QA');
    final values = {
      for (final k in [
        'name',
        'dose',
        'instructions',
        'times',
        'days_of_week',
        'start_date',
        'end_date',
        'version'
      ])
        k: plan[k]
    };
    values['dose'] = 'Cambio simultáneo QA';
    await web.patch('/patients/$id/medications/$mid', data: values);
    await tap(tester, find.byKey(const Key('med-save')));
    await waitFor(
        tester,
        find.text(
            'El medicamento cambió o está descontinuado. Actualiza antes de editar.'));
    expect(
        tester
            .widget<ElevatedButton>(find.byKey(const Key('med-save')))
            .onPressed,
        isNull);
    await tap(tester, find.byKey(const Key('med-close')));
    await tap(tester, find.text('Revisar listado'));
    await see(tester, name);
    await leave(tester);

    await login(tester, 'doctor');
    await openHealth(tester);
    await see(tester, name);
    await tap(tester, find.byKey(Key('med-edit-$mid')));
    await enter(tester, 'med-dose', 'Revisión médica ficticia QA');
    await tap(tester, find.byKey(const Key('med-save')));
    await see(tester, name);
    await leave(tester);

    await login(tester, 'caregiver');
    await openHealth(tester);
    final notices = NativeReminderPort(LocalNotices());
    expect(await notices.permission(), true);
    await notices.probe();
    await tester.pump(const Duration(seconds: 1));
    expect(await notices.activeCount(), greaterThan(0));
    await notices.cancel(1);
    await notices.schedule(
        9999, DateTime.now().toUtc().add(const Duration(hours: 1)));
    expect(
        (await notices.plugin.pendingNotificationRequests())
            .any((n) => n.id == 9999),
        true);
    await notices.cancel(9999);
    await tap(tester, find.byKey(const Key('med-enable-reminders')));
    await tap(tester, find.text('Continuar'));
    await waitFor(tester, find.byKey(const Key('med-local-reminders-status')));
    expect(await notices.plugin.pendingNotificationRequests(), isNotEmpty);
    await see(tester, name);
    expect(find.byKey(const Key('med-create')), findsNothing);
    expect(find.byKey(Key('med-edit-$mid')), findsNothing);
    await tap(tester, find.byKey(const Key('med-doses-tab')));
    await see(tester, name);
    final guarded = Dio(BaseOptions(
        baseUrl: '${AppConfig.apiBaseUrl}/api/v1',
        headers: {
          'Authorization': 'Bearer ${await TokenStorage().accessToken}'
        },
        validateStatus: (s) => s != null && s < 500));
    final doses = await allDoses(guarded, id);
    final dose = doses
        .firstWhere((d) => d['medication_id'] == mid && d['time'] == '00:01');
    await tap(tester, find.byKey(Key('dose-omitted-${dose['dose_id']}')));
    await waitFor(tester, find.byKey(const Key('dose-reason')));
    await tester.enterText(find.byKey(const Key('dose-reason')),
        'Prueba de registro; sin administración real');
    await tap(tester, find.byKey(const Key('dose-confirm')));
    await ready(tester);
    await see(tester, name);
    final after = await allDoses(guarded, id);
    expect(after.firstWhere((d) => d['dose_id'] == dose['dose_id'])['status'],
        'omitted');
    expect(
        (await guarded.get('/patients/$private/medications')).statusCode, 403);
    // Permiso nuevo: cuidador puede compartir, sin permisos adicionales de borrado.
    final photos = await guarded.get('/patients/$id/photos');
    expect(photos.data['can_upload'], true);
    await tap(tester, find.byKey(const Key('health-photos')));
    await waitFor(tester, find.byKey(const Key('photos-pick')));
    await tap(tester, find.byKey(const Key('photos-pick')));
    await tester.scrollUntilVisible(find.byKey(const Key('photo-caption')), 140,
        scrollable: find.byType(Scrollable).first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
        find.byKey(const Key('photo-caption')), 'Foto del cuidador QA $tag');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.scrollUntilVisible(find.byKey(const Key('photos-share')), 140,
        scrollable: find.byType(Scrollable).first);
    await tap(tester, find.byKey(const Key('photos-share')));
    await tap(tester, find.text('Compartir foto').last);
    await waitFor(tester, find.byKey(const Key('circle-photo')));
    expect(find.text('Foto del cuidador QA $tag'), findsOneWidget);
    guarded.close();
    await leave(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(await notices.plugin.pendingNotificationRequests(), isEmpty);

    await login(tester, 'elder');
    await waitFor(tester, find.byKey(const Key('elder-photos')));
    expect(find.byType(NavigationBar), findsOneWidget);
    await tap(tester, find.byTooltip('Mis círculos'));
    await openHealth(tester);
    await see(tester, name);
    expect(find.byKey(const Key('med-create')), findsNothing);
    await tap(tester, find.byKey(const Key('med-doses-tab')));
    await see(tester, name);
    expect(find.byKey(Key('dose-omitted-${dose['dose_id']}')), findsNothing);
    expect(find.byKey(Key('dose-taken-${dose['dose_id']}')), findsNothing);
    await leave(tester);
    await login(tester, 'family');
    await openHealth(tester);
    await tap(tester, find.byKey(const Key('health-photos')));
    await waitFor(tester, find.byKey(const Key('circle-photo')));
    expect(find.text('Foto del cuidador QA $tag'), findsOneWidget);
    await leave(tester);
    await web
        .post('/auth/logout', data: {'refresh_token': token['refresh_token']});
    web.close();
  }, timeout: const Timeout(Duration(minutes: 6)));
}
