import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:agecare_app/core/storage/device_storage.dart';
import 'package:agecare_app/features/photos/photo_recovery.dart'
    show privatePhotoCapture;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/medications/prescription_scan.dart';
import 'package:agecare_app/features/medications/medications_panel.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/core/reminders/reminder_service.dart';
import 'medications_test.dart' show MedFake;
import 'support/reminder_fakes.dart';

const recipe =
    'Medicamento: Ficticio QA\nDosis: Solo prueba, no administrar\nHorario: 08:00, 20:00';

class Ocr implements PrescriptionOcr {
  String text = recipe;
  Object? error;
  Completer<String>? pending;
  int reads = 0, closes = 0;
  @override
  Future<String> read(String path) async {
    reads++;
    if (error != null) {
      throw error!;
    }
    return pending != null ? pending!.future : text;
  }

  @override
  Future<void> close() async {
    closes++;
  }
}

Future<void> tap(WidgetTester t, Finder finder) async {
  await t.scrollUntilVisible(finder, 140,
      scrollable: find.byType(Scrollable).first);
  await Scrollable.ensureVisible(t.element(finder), alignment: .5);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

Future<void> mount(WidgetTester t, Ocr ocr,
    {MedFake? repo, Future<String?> Function()? camera}) async {
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        prescriptionCameraProvider
            .overrideWithValue(camera ?? () async => '/private/recipe.jpg'),
        prescriptionOcrFactoryProvider.overrideWithValue(() => ocr),
        if (repo != null) medicationRepositoryProvider.overrideWithValue(repo),
        reminderServiceProvider.overrideWithValue(ReminderService(
            port: FakeReminderPort(),
            store: MemoryReminders(),
            load: (_) async => [])),
      ],
      child: MaterialApp(
          home: Scaffold(
              body: repo == null
                  ? const PrescriptionScanScreen()
                  : MedicationsPanel(
                      patientId: 'fictional',
                      onAccessLost: () {},
                      onDraftChanged: (_) {}))),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  test(
      'L7 cámara privada elimina solo destino transitorio y excluye otro selector',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    FlutterSecureStorage.setMockInitialValues(
        {'circle_photo_picker_v1': 'stale-circle', 'unrelated': 'preserve'});
    try {
      final path = await privatePhotoCapture(() async {
        expect(await deviceStorage.read(key: 'circle_photo_picker_v1'), isNull);
        await expectLater(
            privatePhotoCapture(() async => 'other'), throwsFormatException);
        return '/private/recipe.jpg';
      });
      expect(path, '/private/recipe.jpg');
      expect(await deviceStorage.read(key: 'unrelated'), 'preserve');
      expect(await privatePhotoCapture(() async => 'next'), 'next');
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
  test('L7 fallo de cámara libera exclusión sin asociar destino', () async {
    await expectLater(
        privatePhotoCapture(() async => throw StateError('camera')),
        throwsStateError);
    expect(await privatePhotoCapture(() async => 'retry'), 'retry');
  });
  WidgetController.hitTestWarningShouldBeFatal = true;
  testWidgets('L7 cámara tardía después de cerrar no inicia OCR', (t) async {
    final camera = Completer<String?>(), o = Ocr();
    await mount(t, o, camera: () => camera.future);
    await t.tap(find.text('Fotografiar receta'));
    await t.pump();
    await t.pumpWidget(const SizedBox.shrink());
    camera.complete('/private/late.jpg');
    await t.pumpAndSettle();
    expect(o.reads, 0);
    expect(t.takeException(), isNull);
  });
  test('L7 solo etiquetas explícitas, varias recetas y horarios válidos', () {
    final rows = parsePrescription(
        '$recipe\nMedicamento: Segunda prueba\nDosis: Revisar\nHorario: 12:00');
    expect(rows.length, 2);
    expect(rows.first['times'], ['08:00', '20:00']);
    expect(rows.first['days_of_week'], isEmpty);
    expect(parsePrescription('Tomar 1 cada 8 horas'), isEmpty);
  });
  test('L7 ambigüedad, duplicados y horarios inválidos quedan vacíos', () {
    final rows = parsePrescription(
        'Medicamento: QA\nDosis: Uno\nDosis: Dos\nHorario: 25:90');
    expect(rows.single['dose'], '');
    expect(rows.single['times'], isEmpty);
    expect(parsePrescription(''), isEmpty);
    expect(() => parsePrescription('x' * 20001), throwsFormatException);
  });
  testWidgets('L7 cámara cancelada no invoca OCR ni guarda', (t) async {
    final o = Ocr();
    await mount(t, o, camera: () async => null);
    await tap(t, find.text('Fotografiar receta'));
    expect(o.reads, 0);
    expect(find.text('Completar manualmente'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('L7 error OCR permite reintentar y cerrar el recurso', (t) async {
    final o = Ocr()..error = StateError('OCR');
    await mount(t, o);
    await tap(t, find.text('Fotografiar receta'));
    expect(find.textContaining('No pudimos reconocer'), findsOneWidget);
    expect(o.closes, 1);
    o.error = null;
    await tap(t, find.text('Fotografiar receta'));
    expect(find.text(recipe), findsOneWidget);
    expect(o.closes, 2);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('L7 cerrar durante OCR ignora resultado tardío', (t) async {
    final o = Ocr()..pending = Completer<String>();
    await mount(t, o);
    await t.tap(find.text('Fotografiar receta'));
    await t.pump();
    await t.pumpWidget(const SizedBox.shrink());
    o.pending!.complete(recipe);
    await t.pumpAndSettle();
    expect(o.closes, 1);
    expect(t.takeException(), isNull);
  });
  testWidgets('L7 lector no obtiene acceso al escaneo', (t) async {
    final o = Ocr(), repo = MedFake()..editor = false;
    await mount(t, o, repo: repo);
    expect(find.byKey(const Key('med-scan')), findsNothing);
    expect(o.reads, 0);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
      'L7 revisión editable no guarda hasta confirmar; retry conserva id y no imagen',
      (t) async {
    final o = Ocr(), repo = MedFake();
    await mount(t, o, repo: repo);
    await tap(t, find.byKey(const Key('med-scan')));
    await tap(t, find.text('Fotografiar receta'));
    expect(repo.writes, isEmpty);
    await tap(t, find.byType(DropdownButtonFormField<int>));
    await t.tap(find.text('1: Ficticio QA').last);
    await t.pumpAndSettle();
    await tap(t, find.text('Revisar medicamento seleccionado'));
    expect(repo.writes, isEmpty);
    await t.scrollUntilVisible(find.byKey(const Key('med-name')), 140,
        scrollable: find.byType(Scrollable).first);
    await t.enterText(find.byKey(const Key('med-name')), 'Nombre revisado');
    await tap(t, find.widgetWithText(FilterChip, 'Lun'));
    repo.saveError = ApiException.network();
    await tap(t, find.byKey(const Key('med-save')));
    expect(repo.writes.length, 1);
    repo.saveError = null;
    await tap(t, find.byKey(const Key('med-save')));
    expect(repo.writes.length, 2);
    expect(repo.writes[0], repo.writes[1]);
    expect(repo.writes.last['name'], 'Nombre revisado');
    expect(
        repo.writes.last.keys,
        unorderedEquals([
          'name',
          'dose',
          'instructions',
          'times',
          'days_of_week',
          'start_date',
          'end_date',
          'client_id'
        ]));
    expect(o.closes, 1);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
