import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/features/routine/data/routine_repository.dart';
import 'package:agecare_app/features/routine/presentation/routine_controller.dart';
import 'package:agecare_app/features/routine/presentation/routine_panel.dart';

const input = ActivityInput(
    title: 'Paseo', notes: 'Con compañía', date: '2026-11-02', time: '09:30');
RoutineActivity activity(
        {int version = 1,
        bool canEdit = true,
        bool change = true,
        bool done = false}) =>
    RoutineActivity.fromJson({
      'activity_id': 'uno',
      'title': 'Paseo',
      'notes': 'Con compañía',
      'activity_date': '2026-11-02',
      'activity_time': '09:30',
      'status': done ? 'done' : 'pending',
      'version': version,
      'can_edit': canEdit,
      'can_change_status': change
    });

class FakeRoutine implements RoutineRepository {
  RoutineDay day = RoutineDay(
      activities: [activity()],
      date: '2026-11-02',
      canEdit: true,
      hasMore: false);
  Object? loadError, memberError, editError, statusError, createError;
  Future<RoutineDay> Function()? delayed;
  final attempts = <(ActivityInput, String)>[];
  int statusCalls = 0, editCalls = 0;
  int? lastVersion;
  String? requestedDate;
  CancelToken? cancel;
  @override
  Future<RoutineDay> load(
      String patient, String? date, int page, CancelToken cancel) async {
    this.cancel = cancel;
    requestedDate = date;
    if (loadError != null) throw loadError!;
    return delayed != null ? delayed!() : day;
  }

  @override
  Future<RoutineActivity> create(String patient, ActivityInput input, String id,
      CancelToken cancel) async {
    attempts.add((input, id));
    if (createError != null) throw createError!;
    return activity();
  }

  @override
  Future<RoutineActivity> edit(String patient, RoutineActivity original,
      ActivityInput input, CancelToken cancel) async {
    editCalls++;
    lastVersion = original.version;
    if (editError != null) throw editError!;
    return activity(version: 2);
  }

  @override
  Future<RoutineActivity> changeStatus(String patient, RoutineActivity original,
      bool done, CancelToken cancel) async {
    statusCalls++;
    lastVersion = original.version;
    if (statusError != null) throw statusError!;
    return activity(version: 2, done: done);
  }

  @override
  Future<void> verifyMembership(String patient, CancelToken cancel) async {
    if (memberError != null) throw memberError!;
  }
}

void main() {
  testWidgets(
      'calendario consulta el día elegido y retira actividades del día anterior',
      (tester) async {
    final repo = FakeRoutine();
    await tester.pumpWidget(ProviderScope(
        overrides: [routineRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
            home: Scaffold(
                body: RoutinePanel(
          patientId: 'a',
          onAccessLost: () {},
          onDraftChanged: (_) {},
        )))));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarDatePicker), findsOneWidget);
    final response = Completer<RoutineDay>();
    repo.delayed = () => response.future;
    tester
        .widget<CalendarDatePicker>(find.byType(CalendarDatePicker))
        .onDateChanged(DateTime(2026, 12, 31));
    await tester.pump();
    expect(repo.requestedDate, '2026-12-31');
    expect(find.byKey(const Key('activity-edit-uno')), findsNothing);
    response.complete(const RoutineDay(
        activities: [], date: '2026-12-31', canEdit: true, hasMore: false));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<CalendarDatePicker>(find.byType(CalendarDatePicker))
            .initialDate,
        DateTime(2026, 12, 31));
    expect(find.text('Paseo'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  test(
      'comprobación interrumpida conserva el identificador de una creación incierta',
      () async {
    final repo = FakeRoutine();
    final c = RoutineController(
        repository: repo, patientId: 'a', onAccessLost: () {});
    addTearDown(c.dispose);
    await c.load();
    repo.createError = ApiException.network();
    await c.save(input);
    repo.loadError = const ApiException(
        statusCode: 403, code: 'FORBIDDEN', message: 'Sin acceso');
    repo.memberError = ApiException.network();
    await c.load();
    expect(c.pendingCreate, isNotNull);
    expect(c.accessLost, false);
    repo.loadError = null;
    repo.memberError = null;
    repo.createError = null;
    await c.recheckWhileEditing();
    expect(await c.save(input), true);
    expect(repo.attempts[0].$2, repo.attempts[1].$2);
  });

  test(
      'hoy se solicita al servidor y conserva fecha de Santiago sin convertirla al teléfono',
      () async {
    final repo = FakeRoutine();
    final c = RoutineController(
        repository: repo, patientId: 'a', onAccessLost: () {});
    addTearDown(c.dispose);
    await c.load(today: true);
    expect(repo.requestedDate, isNull);
    expect(c.day!.date, '2026-11-02');
    expect(c.day!.activities.single.time, '09:30');
  });
  test(
      'respuesta de creación perdida conserva UUID y contenido para el reintento',
      () async {
    final repo = FakeRoutine();
    final c = RoutineController(
        repository: repo, patientId: 'a', onAccessLost: () {});
    addTearDown(c.dispose);
    await c.load();
    repo.createError = ApiException.network();
    expect(await c.save(input), false);
    repo.createError = null;
    expect(
        await c.save(const ActivityInput(
            title: 'Otro', notes: '', date: '2026-11-03', time: '10:00')),
        true);
    expect(repo.attempts[0].$2, repo.attempts[1].$2);
    expect(repo.attempts[0].$1, repo.attempts[1].$1);
    expect(c.pendingCreate, isNull);
  });
  test('409 impide sobrescribir una edición que cambió en otra pantalla',
      () async {
    final repo = FakeRoutine();
    final c = RoutineController(
        repository: repo, patientId: 'a', onAccessLost: () {});
    addTearDown(c.dispose);
    await c.load();
    repo.editError = const ApiException(
        statusCode: 409,
        code: 'ACTIVITY_CHANGED',
        message: 'Otra persona cambió esta actividad.');
    expect(await c.save(input, original: activity(version: 3)), false);
    expect(repo.lastVersion, 3);
    expect(c.conflict, true);
    await c.save(input, original: activity(version: 3));
    expect(repo.editCalls, 1);
  });
  test('permiso médico restringe solo la agenda y no expulsa del círculo',
      () async {
    var lost = 0;
    final repo = FakeRoutine();
    repo.loadError = const ApiException(
        statusCode: 403, code: 'FORBIDDEN', message: 'Sin permiso');
    final c = RoutineController(
        repository: repo, patientId: 'a', onAccessLost: () => lost++);
    addTearDown(c.dispose);
    await c.load();
    expect(c.restricted, true);
    expect(lost, 0);
    expect(c.accessLost, false);
    expect(c.day, isNull);
  });
  test(
      'ficha archivada retira agenda y borradores cuando la membresía es rechazada',
      () async {
    var lost = 0;
    final repo = FakeRoutine();
    final c = RoutineController(
        repository: repo, patientId: 'a', onAccessLost: () => lost++);
    addTearDown(c.dispose);
    await c.load();
    repo.createError = ApiException.network();
    await c.save(input);
    expect(c.pendingCreate, isNotNull);
    repo.loadError = repo.memberError = const ApiException(
        statusCode: 403, code: 'FORBIDDEN', message: 'Archivada');
    await c.load();
    expect(c.day, isNull);
    expect(c.pendingCreate, isNull);
    expect(c.accessLost, true);
    expect(lost, 1);
  });
  test(
      'Adulto mayor no crea ni deshace marcas ajenas aunque se invoque el controlador',
      () async {
    final repo = FakeRoutine();
    repo.day = RoutineDay(
        activities: [activity(canEdit: false, change: false, done: true)],
        date: '2026-11-02',
        canEdit: false,
        hasMore: false);
    final c = RoutineController(
        repository: repo, patientId: 'a', onAccessLost: () {});
    addTearDown(c.dispose);
    await c.load();
    expect(await c.save(input), false);
    await c.setStatus(repo.day.activities.single, false);
    expect(repo.attempts, isEmpty);
    expect(repo.statusCalls, 0);
  });
  test(
      'cambio de estado envía versión y refresca tras respuesta perdida sin repetir escritura',
      () async {
    final repo = FakeRoutine();
    final c = RoutineController(
        repository: repo, patientId: 'a', onAccessLost: () {});
    addTearDown(c.dispose);
    await c.load();
    repo.statusError = ApiException.network();
    repo.day = RoutineDay(
        activities: [activity(version: 5, done: true)],
        date: '2026-11-02',
        canEdit: true,
        hasMore: false);
    await c.setStatus(activity(version: 4), true);
    expect(repo.lastVersion, 4);
    expect(repo.statusCalls, 1);
    expect(c.day!.activities.single.done, true);
    expect(c.feedback, contains('No pudimos confirmar'));
  });
  test('consulta tardía después de salir no vuelve a mostrar actividades',
      () async {
    final repo = FakeRoutine();
    final result = Completer<RoutineDay>();
    repo.delayed = () => result.future;
    final c = RoutineController(
        repository: repo, patientId: 'a', onAccessLost: () {});
    final pending = c.load();
    c.dispose();
    result.complete(repo.day);
    await pending;
    expect(c.day, isNull);
    expect(repo.cancel!.isCancelled, true);
  });
  testWidgets(
      'agenda de Adulto mayor muestra marcas sin ofrecer crear ni editar',
      (tester) async {
    final repo = FakeRoutine();
    repo.day = RoutineDay(
        activities: [activity(canEdit: false, change: false, done: true)],
        date: '2026-11-02',
        canEdit: false,
        hasMore: false);
    await tester.pumpWidget(ProviderScope(
        overrides: [routineRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
            home: Scaffold(
                body: RoutinePanel(
                    patientId: 'a',
                    onAccessLost: () {},
                    onDraftChanged: (_) {})))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('agenda-create')), findsNothing);
    final mark = find.text('Esta marca fue realizada por otro integrante.');
    await tester.scrollUntilVisible(mark, 150,
        scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('activity-edit-uno')), findsNothing);
    expect(find.byKey(const Key('activity-status-uno')), findsNothing);
    expect(mark, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
      'formulario accesible con texto al 200 por ciento y teclado abierto',
      (tester) async {
    tester.view.physicalSize = const Size(420, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = FakeRoutine();
    await tester.pumpWidget(ProviderScope(
        overrides: [routineRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(2),
                    viewInsets: const EdgeInsets.only(bottom: 300)),
                child: child!),
            home: Scaffold(
                body: RoutinePanel(
                    patientId: 'a',
                    onAccessLost: () {},
                    onDraftChanged: (_) {})))));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('agenda-create')), 160,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(
        tester.element(find.byKey(const Key('agenda-create'))),
        alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('agenda-create')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
        find.byKey(const Key('activity-title')), 120,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('activity-title')), findsOneWidget);
    await tester.enterText(
        find.byKey(const Key('activity-title')), 'Rutina accesible');
    expect(tester.takeException(), isNull);
    expect(
        find.byKey(const Key('activity-save')).hitTestable(), findsOneWidget);
    await tester.tap(find.byKey(const Key('activity-save')));
    await tester.pumpAndSettle();
    expect(repo.attempts, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
