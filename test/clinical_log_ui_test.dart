import 'package:agecare_app/features/controls/data/controls_repository.dart';
import 'package:agecare_app/features/controls/presentation/controls_panel.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'controls_test.dart' show FakeControls;

class LogFake extends FakeControls {
  String? filter, savedKind;
  bool author = true;
  @override
  Future<ControlsPage> load(String p, int page, CancelToken cancel,
      {String? kind}) async {
    filter = kind;
    return ControlsPage(
        canEdit: true,
        hasMore: false,
        clinicalLog: true,
        items: [
          CareControl.fromJson({
            'control_id': 'qa',
            'control_date': '2026-12-01',
            'notes': 'Nota clínica QA',
            'version': 1,
            'kind': kind ?? 'note',
            'author_name': 'Dra. QA',
            'author_id': 'qa-user',
            'can_edit': author,
            'can_delete': true,
            'edited_by': 'Dra. QA',
            'edited_at': '2026-12-01T15:00:00Z',
          })
        ]);
  }

  @override
  Future<void> save(String p, String date, String notes, CareControl? original,
      CancelToken cancel,
      {String kind = 'control', bool clinicalLog = false}) async {
    savedKind = kind;
    writes++;
  }
}

Future<void> showLog(WidgetTester t, LogFake repo) async {
  await t.pumpWidget(ProviderScope(
      overrides: [controlsRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
          home: Scaffold(
              body: ControlsPanel(
                  patientId: 'p',
                  onAccessLost: () {},
                  onDraftChanged: (_) {})))));
  await t.pumpAndSettle();
}

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;
  testWidgets('bitácora muestra tipo, autor, edición y filtro', (t) async {
    final repo = LogFake();
    await showLog(t, repo);
    expect(find.text('Bitácora clínica'), findsOneWidget);
    expect(find.text('Autor: Dra. QA'), findsOneWidget);
    expect(find.textContaining('Editado por Dra. QA'), findsOneWidget);
    await t.tap(find.byKey(const Key('controls-kind-filter')));
    await t.pumpAndSettle();
    await t.tap(find.text('Examen').last);
    await t.pumpAndSettle();
    expect(repo.filter, 'exam');
  });
  testWidgets('no ofrece edición ajena aunque el perfil pueda crear',
      (t) async {
    await showLog(t, LogFake()..author = false);
    expect(find.byKey(const Key('control-edit-qa')), findsNothing);
    expect(find.byKey(const Key('control-create')), findsOneWidget);
    expect(find.byKey(const Key('control-delete-qa')), findsOneWidget);
  });
  testWidgets('formulario guarda el tipo elegido', (t) async {
    final repo = LogFake();
    await showLog(t, repo);
    await t.tap(find.byKey(const Key('control-create')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('control-kind')));
    await t.pumpAndSettle();
    await t.tap(find.text('Indicación').last);
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('control-notes')), 'Indicación QA');
    await t.tap(find.byKey(const Key('control-save')));
    await t.pumpAndSettle();
    expect(repo.savedKind, 'instruction');
  });
}
