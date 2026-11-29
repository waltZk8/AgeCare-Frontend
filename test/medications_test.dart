import 'dart:async';
import 'support/reminder_fakes.dart';
import 'package:agecare_app/core/reminders/reminder_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/medications/medications_panel.dart';
import 'package:agecare_app/core/network/api_exception.dart';

class MedFake implements MedicationRepository {
  bool editor = true;
  bool showDose = false, logged = false;
  int logCalls = 0;
  Object? error, saveError, memberError;
  final writes = <Map<String, dynamic>>[];
  CancelToken? cancel;
  Completer<Map<String, dynamic>>? delayed;
  @override
  Future<Map<String, dynamic>> load(
      String p, bool doses, String? date, int page, CancelToken c) async {
    cancel = c;
    if (error != null) throw error!;
    return delayed != null
        ? delayed!.future
        : {
            'items': <Map<String, dynamic>>[
              if (doses && showDose)
                {
                  'dose_id': 'dose-one',
                  'medication_id': 'med-one',
                  'name': 'Ficticio',
                  'dose': 'Solo prueba',
                  'instructions': '',
                  'time': '09:00',
                  'status': logged ? 'omitted' : 'pending',
                  'reason': logged ? 'QA' : '',
                  'version': logged ? 2 : 1,
                  'can_log': !logged
                }
            ],
            'can_edit': editor,
            'has_more': false,
            'date': '2026-11-05'
          };
  }

  @override
  Future<void> save(
      String p, Map<String, dynamic> input, String? id, CancelToken c) async {
    writes.add(Map.of(input));
    if (saveError != null) throw saveError!;
  }

  @override
  Future<void> log(Map<String, dynamic> d, String status, String reason,
      CancelToken c) async {
    logCalls++;
    logged = true;
  }

  @override
  Future<void> discontinue(
      String p, Map<String, dynamic> d, CancelToken c) async {}
  @override
  Future<void> membership(String p, CancelToken c) async {
    if (memberError != null) throw memberError!;
  }
}

void main() {
  Future<void> mount(WidgetTester t, MedFake repo,
      {VoidCallback? lost, ReminderService? reminders}) async {
    await t.pumpWidget(ProviderScope(
        overrides: [
          medicationRepositoryProvider.overrideWithValue(repo),
          reminderServiceProvider.overrideWithValue(reminders ??
              ReminderService(
                  port: FakeReminderPort(),
                  store: MemoryReminders(),
                  load: (_) async => []))
        ],
        child: MaterialApp(
            home: Scaffold(
                body: MedicationsPanel(
                    patientId: 'fictional',
                    onAccessLost: lost ?? () {},
                    onDraftChanged: (_) {})))));
    await t.pumpAndSettle();
  }

  testWidgets('retiro de membresía cancela los avisos ya programados',
      (t) async {
    final port = FakeReminderPort();
    final reminders = ReminderService(
        port: port,
        store: MemoryReminders(),
        load: (_) async => [
              {
                'status': 'pending',
                'can_log': true,
                'scheduled_at': DateTime.now()
                    .toUtc()
                    .add(const Duration(hours: 1))
                    .toIso8601String()
              }
            ]);
    await reminders.bind('qa');
    await reminders.enable('fictional');
    expect(port.scheduled, isNotEmpty);
    const denied = ApiException(
        statusCode: 403, code: 'FORBIDDEN', message: 'Sin permiso');
    final repo = MedFake()
      ..error = denied
      ..memberError = denied;
    await mount(t, repo, reminders: reminders);
    expect(port.scheduled, isEmpty);
    expect(await reminders.enabled('fictional'), false);
  });

  testWidgets('un 401 pasajero de membresía conserva los recordatorios',
      (t) async {
    final port = FakeReminderPort();
    final reminders = ReminderService(
      port: port,
      store: MemoryReminders(),
      load: (_) async => [
        {
          'status': 'pending',
          'can_log': true,
          'scheduled_at': DateTime.now()
              .toUtc()
              .add(const Duration(hours: 1))
              .toIso8601String(),
        },
      ],
    );
    await reminders.bind('qa');
    await reminders.enable('fictional');
    final before = Map.of(port.scheduled);
    const unauthorized = ApiException(
        statusCode: 401, code: 'UNAUTHORIZED', message: 'Sesión no confirmada');
    var accessLost = false;
    await mount(
        t,
        MedFake()
          ..error = unauthorized
          ..memberError = unauthorized,
        reminders: reminders,
        lost: () => accessLost = true);
    expect(port.scheduled, before);
    expect(await reminders.enabled('fictional'), true);
    expect(accessLost, false);
  });

  Future<void> press(WidgetTester t, String key) async {
    await t.scrollUntilVisible(find.byKey(Key(key)), 140,
        scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(t.element(find.byKey(Key(key))),
        alignment: .5);
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key(key)));
    await t.pumpAndSettle();
  }

  Future<void> open(WidgetTester t) async {
    await press(t, 'med-create');
    await t.scrollUntilVisible(find.byKey(const Key('med-name')), 140,
        scrollable: find.byType(Scrollable).first);
    await t.enterText(find.byKey(const Key('med-name')), 'Ficticio QA');
    await t.scrollUntilVisible(find.byKey(const Key('med-dose')), 140,
        scrollable: find.byType(Scrollable).first);
    await t.enterText(
        find.byKey(const Key('med-dose')), 'Solo prueba, no administrar');
    await t.pumpAndSettle();
  }

  testWidgets('lector consulta sin crear y alarmas se muestran no activadas',
      (t) async {
    final r = MedFake()..editor = false;
    await mount(t, r);
    expect(find.byKey(const Key('med-create')), findsNothing);
    expect(find.byKey(const Key('med-reminders-status')), findsOneWidget);
  });
  testWidgets('creación incierta conserva client_id y payload exactos',
      (t) async {
    final r = MedFake()..saveError = ApiException.network();
    await mount(t, r);
    await open(t);
    await t.tap(find.byKey(const Key('med-save')));
    await t.pumpAndSettle();
    expect(r.writes, hasLength(1));
    await t.tap(find.byKey(const Key('med-save')));
    await t.pumpAndSettle();
    expect(r.writes, hasLength(2));
    expect(r.writes[0], r.writes[1]);
    expect(r.writes[0]['start_date'], '2026-11-05');
    r.saveError = null;
    await t.tap(find.byKey(const Key('med-save')));
    await t.pumpAndSettle();
    expect(find.byType(MedicationForm), findsNothing);
  });
  testWidgets(
      'datos inválidos no llaman API y conflictos bloquean sobrescritura',
      (t) async {
    final r = MedFake()
      ..saveError = const ApiException(
          statusCode: 409, code: 'CHANGED', message: 'Registro modificado');
    await mount(t, r);
    await press(t, 'med-create');
    await t.tap(find.byKey(const Key('med-save')));
    await t.pumpAndSettle();
    expect(r.writes, isEmpty);
    await t.scrollUntilVisible(find.byKey(const Key('med-name')), 140,
        scrollable: find.byType(Scrollable).first);
    await t.enterText(find.byKey(const Key('med-name')), 'QA');
    await t.scrollUntilVisible(find.byKey(const Key('med-dose')), 140,
        scrollable: find.byType(Scrollable).first);
    await t.enterText(find.byKey(const Key('med-dose')), 'QA');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('med-save')));
    await t.pumpAndSettle();
    expect(
        t.widget<ElevatedButton>(find.byKey(const Key('med-save'))).onPressed,
        isNull);
    await t.scrollUntilVisible(find.byKey(const Key('med-end')), 140,
        scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('med-close')).hitTestable(), findsOneWidget);
  });
  testWidgets('archivo elimina formulario y datos del módulo', (t) async {
    final r = MedFake();
    bool lost = false;
    await mount(t, r, lost: () => lost = true);
    await open(t);
    r.saveError = r.memberError = const ApiException(
        statusCode: 403, code: 'FORBIDDEN', message: 'Sin acceso');
    await t.tap(find.byKey(const Key('med-save')));
    await t.pumpAndSettle();
    expect(lost, true);
    expect(find.byType(MedicationForm), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
    expect(r.cancel!.isCancelled, true);
  });
  testWidgets('respuesta tardía al cerrar no produce excepción', (t) async {
    final r = MedFake()..delayed = Completer<Map<String, dynamic>>();
    await t.pumpWidget(ProviderScope(
        overrides: [
          medicationRepositoryProvider.overrideWithValue(r),
          reminderServiceProvider.overrideWithValue(ReminderService(
              port: FakeReminderPort(),
              store: MemoryReminders(),
              load: (_) async => []))
        ],
        child: MaterialApp(
            home: Scaffold(
                body: MedicationsPanel(
                    patientId: 'p',
                    onAccessLost: () {},
                    onDraftChanged: (_) {})))));
    await t.pump();
    await t.pumpWidget(const SizedBox.shrink());
    r.delayed!.complete({'items': []});
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(r.cancel!.isCancelled, true);
  });
  testWidgets('omisión requiere motivo y el diálogo se descarta sin errores',
      (t) async {
    final r = MedFake()
      ..editor = false
      ..showDose = true;
    await mount(t, r);
    await press(t, 'med-doses-tab');
    await press(t, 'dose-omitted-dose-one');
    await t.tap(find.byKey(const Key('dose-confirm')));
    await t.pumpAndSettle();
    expect(r.logCalls, 0);
    expect(find.text('Indica un motivo.'), findsOneWidget);
    await t.enterText(find.byKey(const Key('dose-reason')), 'QA');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('dose-confirm')));
    await t.pumpAndSettle();
    expect(r.logCalls, 1);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
