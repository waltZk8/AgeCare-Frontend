import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/features/controls/data/controls_repository.dart';
import 'package:agecare_app/features/controls/presentation/controls_controller.dart';
import 'package:agecare_app/features/controls/presentation/controls_panel.dart';

CareControl row({int version = 3}) => CareControl.fromJson({
      'control_id': 'one',
      'control_date': '2026-11-04',
      'notes': 'Control ficticio',
      'version': version
    });
const denied =
    ApiException(statusCode: 403, code: 'FORBIDDEN', message: 'Sin permiso');

class FakeControls implements ControlsRepository {
  bool canEdit = true;
  Object? loadError, saveError, membershipError;
  Future<ControlsPage> Function()? delayed;
  int writes = 0, lastPage = 0;
  int? version;
  String? date, notes;
  CancelToken? cancel;
  @override
  Future<ControlsPage> load(String p, int page, CancelToken cancel,
      {String? kind}) async {
    this.cancel = cancel;
    lastPage = page;
    if (loadError != null) throw loadError!;
    return delayed != null
        ? delayed!()
        : ControlsPage(items: [row()], canEdit: canEdit, hasMore: page == 1);
  }

  @override
  Future<void> save(String p, String date, String notes, CareControl? original,
      CancelToken cancel,
      {String kind = 'control', bool clinicalLog = false}) async {
    writes++;
    this.date = date;
    this.notes = notes;
    version = original?.version;
    if (saveError != null) throw saveError!;
  }

  @override
  Future<void> delete(String p, CareControl row, CancelToken cancel) async {}

  @override
  Future<void> verifyMembership(String p, CancelToken cancel) async {
    if (membershipError != null) throw membershipError!;
  }
}

void main() {
  late FakeControls repo;
  late ControlsController c;
  bool lost = false;
  setUp(() {
    repo = FakeControls();
    lost = false;
    c = ControlsController(
        repository: repo, patientId: 'p', onAccessLost: () => lost = true);
  });
  tearDown(() => c.dispose());
  test('guarda fecha civil sin UTC, notas y versión; pagina listado', () async {
    await c.load();
    expect(await c.save('2026-11-04', '  Nota  ', original: row()), true);
    expect(repo.date, '2026-11-04');
    expect(repo.notes, 'Nota');
    expect(repo.version, 3);
    await c.load(requestedPage: 2);
    expect(repo.lastPage, 2);
    expect(c.page, 2);
  });
  test('resultado incierto bloquea reenvío incluso tras actualizar permisos',
      () async {
    await c.load();
    repo.saveError = ApiException.timeout();
    expect(await c.save('2026-11-04', 'Nota'), false);
    expect(c.reviewRequired, true);
    await c.load();
    await c.save('2026-11-04', 'Nota');
    expect(repo.writes, 1);
    expect(c.feedback, contains('Puede haberse realizado'));
  });
  test('conflicto conserva versión y exige revisión sin sobrescritura',
      () async {
    await c.load();
    repo.saveError = const ApiException(
        statusCode: 409,
        code: 'CONTROL_CHANGED',
        message: 'Control modificado');
    await c.save('2026-11-04', 'Edición', original: row());
    expect(c.reviewRequired, true);
    expect(c.feedback, 'Control modificado');
    expect(repo.version, 3);
    await c.save('2026-11-04', 'Edición', original: row());
    expect(repo.writes, 1);
  });
  test('validación vacíos fechas imposibles y longitud sin enviar', () async {
    await c.load();
    await c.save('2026-02-30', 'Nota');
    await c.save('2026-11-04', ' ');
    await c.save('2026-11-04', 'x' * 1201);
    expect(repo.writes, 0);
  });
  test('adulto mayor consulta sin escribir aunque se invoque controlador',
      () async {
    repo.canEdit = false;
    await c.load();
    await c.save('2026-11-04', 'Nota');
    expect(repo.writes, 0);
    expect(c.data, isNotNull);
  });
  test(
      'rechazo de una acción comprueba membresía sin expulsar injustificadamente',
      () async {
    await c.load();
    repo.saveError = denied;
    await c.save('2026-11-04', 'Nota');
    expect(lost, false);
    expect(c.stale, true);
    expect(c.canEdit, false);
  });
  test('archivo retira controles y cancela solicitudes', () async {
    await c.load();
    repo.loadError = denied;
    repo.membershipError = denied;
    await c.load();
    expect(lost, true);
    expect(c.data, isNull);
    expect(c.cancel.isCancelled, true);
  });
  test('red caída no expone un listado antiguo ni permite editarlo', () async {
    await c.load();
    repo.loadError = ApiException.network();
    await c.load();
    expect(c.data, isNull);
    expect(c.canEdit, false);
    expect(lost, false);
  });
  test('422 permite corregir formulario sin marcar creación incierta',
      () async {
    await c.load();
    repo.saveError = const ApiException(
        statusCode: 422, code: 'VALIDATION_ERROR', message: 'Fecha inválida');
    await c.save('2026-11-04', 'Nota');
    expect(c.reviewRequired, false);
    repo.saveError = null;
    expect(await c.save('2026-11-05', 'Corrección'), true);
    expect(repo.writes, 2);
  });
  test('consulta tardía tras cerrar no repone datos ni notifica', () async {
    final delayed = Completer<ControlsPage>();
    repo.delayed = () => delayed.future;
    final closed = ControlsController(
        repository: repo, patientId: 'other', onAccessLost: () {});
    final pending = closed.load();
    closed.dispose();
    delayed
        .complete(const ControlsPage(items: [], canEdit: true, hasMore: false));
    await pending;
    expect(closed.data, isNull);
    expect(repo.cancel!.isCancelled, true);
  });
  testWidgets('lector no muestra creación ni edición', (tester) async {
    repo.canEdit = false;
    await tester.pumpWidget(ProviderScope(
        overrides: [controlsRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
            home: Scaffold(
                body: ControlsPanel(
                    patientId: 'p',
                    onAccessLost: () {},
                    onDraftChanged: (_) {})))));
    await tester.pumpAndSettle();
    expect(find.text('Control ficticio'), findsOneWidget);
    expect(find.byKey(const Key('control-create')), findsNothing);
    expect(find.byKey(const Key('control-edit-one')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('formulario con texto 200% teclado valida vacío y guarda',
      (tester) async {
    tester.view.physicalSize = const Size(420, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
        overrides: [controlsRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                    textScaler: const TextScaler.linear(2),
                    viewInsets: const EdgeInsets.only(bottom: 280)),
                child: child!),
            home: Scaffold(
                body: ControlsPanel(
                    patientId: 'p',
                    onAccessLost: () {},
                    onDraftChanged: (_) {})))));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
        find.byKey(const Key('control-create')), 120,
        scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(
        tester.element(find.byKey(const Key('control-create'))),
        alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('control-create')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('control-save')));
    await tester.pumpAndSettle();
    expect(repo.writes, 0);
    await tester.scrollUntilVisible(find.byKey(const Key('control-notes')), 120,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('control-notes')), 'Registro ficticio accesible');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('control-save')).hitTestable(), findsOneWidget);
    await tester.tap(find.byKey(const Key('control-save')));
    await tester.pumpAndSettle();
    expect(repo.writes, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
