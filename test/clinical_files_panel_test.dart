import 'dart:typed_data';
import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/controls/data/clinical_file_cache.dart';
import 'package:agecare_app/features/controls/data/clinical_files_repository.dart';
import 'package:agecare_app/features/controls/presentation/clinical_files_panel.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_filex/open_filex.dart';
import 'workspace_navigation_test.dart' show NavigationSession;

class FilesFake implements ClinicalFilesRepository {
  bool writer = true, failUpload = false;
  int downloads = 0, uploads = 0, deletes = 0;
  final clients = <String>[];
  final items = <Map<String, dynamic>>[
    {
      'attachment_id': 'qa-file',
      'filename': 'qa.pdf',
      'media_type': 'application/pdf',
      'byte_size': 5
    }
  ];
  @override
  Future<Map<String, dynamic>> list(String p, String r, CancelToken c) async =>
      {'items': items, 'version': 1, 'can_edit': writer};
  @override
  Future<void> upload(String p, String r, ChosenClinicalFile f, String id,
      int version, CancelToken c) async {
    uploads++;
    clients.add(id);
    if (failUpload) throw ApiException.network();
  }

  @override
  Future<Uint8List> download(
      String p, String r, String id, CancelToken c) async {
    downloads++;
    return Uint8List.fromList([1, 2, 3]);
  }

  @override
  Future<void> delete(
      String p, String r, String id, int version, CancelToken c) async {
    deletes++;
    items.clear();
  }
}

class WidgetFilesCache implements ClinicalFileCache {
  String? owner;
  @override
  Future<bool> bindOwner(String? value) async {
    owner = value;
    return true;
  }

  @override
  Future<bool> clear() async {
    owner = null;
    return true;
  }

  @override
  Future<bool> leaveCircle(String patient) async => true;
  @override
  FileLease lease(String user, String patient) =>
      FileLease(user, patient, 0, 0);
  @override
  bool valid(FileLease lease) => lease.owner == owner;
  @override
  Future<ChosenClinicalFile?> pick(FileLease lease) async =>
      ChosenClinicalFile('qa.pdf', Uint8List(3));
  @override
  Future<OpenResult> open(
          FileLease lease, String id, String media, Uint8List bytes) async =>
      OpenResult(type: ResultType.noAppToOpen);
}

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;
  late ClinicalFileCache cache;
  late FilesFake repo;
  setUp(() async {
    repo = FilesFake();
    cache = WidgetFilesCache();
  });
  tearDown(() async {
    await cache.clear();
  });
  Future<void> show(WidgetTester t, {RoleType role = RoleType.family}) async {
    await t.pumpWidget(ProviderScope(
        overrides: [
          clinicalFilesRepositoryProvider.overrideWithValue(repo),
          clinicalFileCacheProvider.overrideWithValue(cache),
          sessionProvider.overrideWith(() => NavigationSession(role)),
        ],
        child: MaterialApp(
            home: Builder(
                builder: (context) => Scaffold(
                    body: TextButton(
                        onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                                builder: (_) => const ClinicalFilesPanel(
                                    patient: 'p', record: 'r'))),
                        child: const Text('Origen QA')))))));
    await t.pumpAndSettle();
    await t.tap(find.text('Origen QA'));
    await t.pumpAndSettle();
  }

  testWidgets(
      'avisa que no hay antivirus y explica que falta visor; cada apertura descarga',
      (t) async {
    await show(t);
    for (var i = 0; i < 2; i++) {
      await t.tap(find.byTooltip('Abrir archivo'));
      await t.pumpAndSettle();
      expect(find.textContaining('no dispone de antivirus'), findsOneWidget);
      expect(repo.downloads, i);
      await t.tap(find.text('Abrir documento').last);
      await t.pumpAndSettle();
      expect(
          find.text(
              'No hay una aplicación instalada que pueda abrir este archivo.'),
          findsOneWidget);
    }
    expect(repo.downloads, 2);
  });
  testWidgets(
      'fallo de subida conserva selección y reintenta con el mismo identificador',
      (t) async {
    await show(t);
    await t.tap(find.byKey(const Key('files-pick')));
    await t.pumpAndSettle();
    repo.failUpload = true;
    await t.tap(find.byKey(const Key('files-upload')));
    await t.pumpAndSettle();
    expect(find.text('Seleccionado: qa.pdf'), findsOneWidget);
    expect(find.text(ApiException.network().message).hitTestable(),
        findsOneWidget);
    repo.failUpload = false;
    await t.tap(find.byKey(const Key('files-upload')));
    await t.pumpAndSettle();
    expect(repo.clients, hasLength(2));
    expect(repo.clients[0], repo.clients[1]);
    expect(find.text('Archivo adjuntado.').hitTestable(), findsOneWidget);
  });
  testWidgets('Cuidadora lee adjuntos aunque la API anterior permita editar',
      (t) async {
    await show(t, role: RoleType.caregiver);
    expect(find.byKey(const Key('files-pick')), findsNothing);
    expect(find.byKey(const Key('files-upload')), findsNothing);
    expect(find.byTooltip('Abrir archivo').hitTestable(), findsOneWidget);
  });

  testWidgets('lector abre pero no selecciona ni borra', (t) async {
    repo.writer = false;
    await show(t);
    expect(find.byKey(const Key('files-pick')), findsNothing);
    expect(find.text('Eliminar adjunto'), findsNothing);
    expect(find.byTooltip('Abrir archivo'), findsOneWidget);
  });
  testWidgets('Atrás confirma antes de perder el archivo seleccionado',
      (t) async {
    await show(t);
    await t.tap(find.byKey(const Key('files-pick')));
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Archivo sin confirmar'), findsOneWidget);
    await t.tap(find.text('Seguir aquí'));
    await t.pumpAndSettle();
    expect(find.text('Seleccionado: qa.pdf'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tap(find.text('Descartar selección').last);
    await t.pumpAndSettle();
    expect(find.text('Origen QA'), findsOneWidget);
    expect(repo.uploads, 0);
  });
}
