import 'dart:typed_data';

import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/core/providers/core_providers.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/controls/data/clinical_file_cache.dart';
import 'package:agecare_app/features/controls/data/clinical_files_repository.dart';
import 'package:agecare_app/features/controls/presentation/documents_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'marketplace_test.dart' show FamilySession;

class _Picker extends ClinicalFileCache {
  @override
  Future<bool> bindOwner(String? owner) async => true;
  @override
  FileLease lease(String owner, String patient) =>
      FileLease(owner, patient, 0, 0);
  @override
  bool valid(FileLease lease) => true;
  @override
  Future<ChosenClinicalFile?> pick(FileLease lease) async =>
      ChosenClinicalFile('control.pdf', Uint8List.fromList([1, 2, 3]));
}

class _Files implements ClinicalFilesRepository {
  final uploads = <(String, String)>[];
  @override
  Future<Map<String, dynamic>> list(
          String patient, String record, CancelToken cancel) async =>
      {'can_edit': true, 'version': 1, 'items': []};
  @override
  Future<void> upload(String patient, String record, ChosenClinicalFile file,
      String clientId, int version, CancelToken cancel) async {
    uploads.add((record, clientId));
    if (uploads.length == 1) throw ApiException.network();
  }

  @override
  Future<void> delete(String patient, String record, String id, int version,
      CancelToken cancel) async {}
  @override
  Future<Uint8List> download(
          String patient, String record, String id, CancelToken cancel) async =>
      Uint8List(0);
}

void main() {
  testWidgets('Documento reintenta adjunto sin crear otro registro', (t) async {
    final dio = Dio();
    var records = 0;
    final files = _Files();
    dio.interceptors.add(InterceptorsWrapper(onRequest: (r, handler) {
      if (r.method == 'POST') records++;
      handler.resolve(Response(
          requestOptions: r,
          statusCode: 200,
          data: r.method == 'POST'
              ? {'control_id': 'registro-qa'}
              : {
                  'can_edit': true,
                  'items': [],
                  'document_request_id_supported': true
                }));
    }));
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
        overrides: [
          sessionProvider.overrideWith(FamilySession.new),
          apiClientProvider.overrideWithValue(ApiClient(dioClient: dio)),
          clinicalFileCacheProvider.overrideWithValue(_Picker()),
          clinicalFilesRepositoryProvider.overrideWithValue(files),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: child!),
          home: const _WhenReady(),
        )));
    await t.pumpAndSettle();
    final list = find.byType(Scrollable).first;
    final pick = find.byKey(const Key('documents-pick'));
    await t.scrollUntilVisible(pick, 100, scrollable: list);
    expect(pick.hitTestable(), findsOneWidget);
    await t.tap(pick.hitTestable());
    await t.pumpAndSettle();
    final title = find.byKey(const Key('documents-title'));
    await t.scrollUntilVisible(title, 100, scrollable: list);
    expect(title.hitTestable(), findsOneWidget);
    await t.enterText(title, 'Control QA');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    final send = find.byKey(const Key('documents-send'));
    for (var attempt = 0; attempt < 2; attempt++) {
      await t.scrollUntilVisible(send, 100, scrollable: list);
      await t.pumpAndSettle();
      expect(send.hitTestable(), findsOneWidget);
      await t.tap(send.hitTestable());
      await t.pumpAndSettle();
      if (attempt == 0) {
        expect(records, 1);
        expect(files.uploads, hasLength(1));
        expect(find.text('Adjuntar al mismo registro'), findsOneWidget);
        expect(find.text(ApiException.network().message).hitTestable(),
            findsOneWidget);
      }
    }
    expect(records, 1);
    expect(files.uploads, hasLength(2));
    expect(files.uploads.first, files.uploads.last);
    final feedback = find.byKey(const Key('documents-feedback'));
    expect(find.text('Documento subido.').hitTestable(), findsOneWidget);
    expect(find.text(ApiException.network().message), findsNothing);
    expect(
        t
            .widgetList<Semantics>(
              find.ancestor(of: feedback, matching: find.byType(Semantics)),
            )
            .any((node) =>
                node.properties.liveRegion == true &&
                node.properties.label == 'Documento subido.'),
        isTrue);
    expect(t.takeException(), isNull);
  });
}

class _WhenReady extends ConsumerWidget {
  const _WhenReady();
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(sessionProvider).hasValue
          ? const DocumentsScreen(patient: 'paciente-qa')
          : const SizedBox();
}
