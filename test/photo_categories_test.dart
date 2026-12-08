import 'dart:convert';
import 'dart:typed_data';
import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/features/controls/presentation/controls_panel.dart';
import 'package:agecare_app/features/photos/photo_recovery.dart';
import 'package:agecare_app/features/photos/photos_panel.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'controls_test.dart' show FakeControls;
import 'photos_test.dart' show PhotosFake, png;

class _PhotoHttp implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  Map<String, dynamic> response = {'items': [], 'can_upload': true};
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    return ResponseBody.fromString(jsonEncode(response), 200, headers: {
      Headers.contentTypeHeader: ['application/json']
    });
  }

  @override
  void close({bool force = false}) {}
}

Future<void> mountGallery(
    WidgetTester t, PhotosFake repo, String category) async {
  await t.pumpWidget(ProviderScope(
      overrides: [
        photoRepositoryProvider.overrideWithValue(repo),
        photoPickerProvider.overrideWithValue(({destination}) async => png),
        controlsRepositoryProvider.overrideWithValue(FakeControls()),
      ],
      child: MaterialApp(
          home: Scaffold(
              body: PhotosPanel(
                  patientId: 'qa',
                  category: category,
                  onAccessLost: () {},
                  onDraftChanged: (_) {})))));
  await t.pumpAndSettle();
}

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test(
      'API general conserva contrato anterior; clínica indica categoría y control',
      () async {
    final adapter = _PhotoHttp();
    final api = ApiClient(
        dioClient: Dio(BaseOptions(baseUrl: 'https://qa.invalid/api/v1'))
          ..httpClientAdapter = adapter);
    addTearDown(api.dispose);
    final repo = ApiPhotoRepository(api);
    final cancel = CancelToken();
    await repo.list('qa', cancel);
    expect(adapter.requests.last.queryParameters, isEmpty);
    await repo.upload('qa', 'Recuerdo', png, cancel);
    expect((adapter.requests.last.data as Map).keys,
        unorderedEquals(['caption', 'image_base64']));
    await repo.list('qa', cancel, category: 'clinical');
    expect(adapter.requests.last.queryParameters['category'], 'clinical');
    await repo.upload('qa', 'Clínica', png, cancel,
        category: 'clinical', controlId: 'control-qa');
    expect((adapter.requests.last.data as Map)['control_id'], 'control-qa');
    expect((adapter.requests.last.data as Map)['category'], 'clinical');
  });
  test('imagen sin clasificación nunca se acepta como clínica', () async {
    final adapter = _PhotoHttp()
      ..response = {
        'image_base64': base64Encode(png),
        'media_type': 'image/jpeg'
      };
    final api = ApiClient(
        dioClient: Dio(BaseOptions(baseUrl: 'https://qa.invalid/api/v1'))
          ..httpClientAdapter = adapter);
    addTearDown(api.dispose);
    final repo = ApiPhotoRepository(api);
    expect(await repo.image('qa', 'g', CancelToken()), png);
    await expectLater(
        repo.image('qa', 'g', CancelToken(), category: 'clinical'),
        throwsFormatException);
  });
  for (final category in ['general', 'clinical']) {
    testWidgets('galería $category muestra solo su categoría y rótulo',
        (t) async {
      final repo = PhotosFake()
        ..items.addAll([
          {'photo_id': 'g', 'caption': 'Recuerdo QA', 'category': 'general'},
          {'photo_id': 'c', 'caption': 'Clínica QA', 'category': 'clinical'},
        ]);
      await mountGallery(t, repo, category);
      expect(repo.listedCategory, category);
      expect(
          find.text(
              category == 'clinical' ? 'Fotografías clínicas' : 'Recuerdos'),
          findsOneWidget);
      expect(find.text(category == 'clinical' ? 'Clínica QA' : 'Recuerdo QA'),
          findsOneWidget);
      expect(find.text(category == 'clinical' ? 'Recuerdo QA' : 'Clínica QA'),
          findsNothing);
    });
    testWidgets('vacío $category conserva botón de subir', (t) async {
      await mountGallery(t, PhotosFake(), category);
      expect(find.byKey(const Key('photos-empty')), findsOneWidget);
      expect(find.byKey(const Key('photos-pick')), findsOneWidget);
    });
  }
  testWidgets(
      'servidor anterior conserva recuerdos y no los etiqueta como clínicos',
      (t) async {
    final repo = PhotosFake()
      ..supportsCategories = false
      ..items.add({'photo_id': 'legacy', 'caption': 'Antigua QA'});
    await mountGallery(t, repo, 'clinical');
    expect(find.text('Antigua QA'), findsNothing);
    expect(find.byKey(const Key('photos-pick')), findsNothing);
    expect(find.textContaining('aún no ofrece fotografías clínicas'),
        findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    await mountGallery(t, repo, 'general');
    expect(find.text('Antigua QA'), findsOneWidget);
    expect(find.byKey(const Key('photos-pick')), findsOneWidget);
  });
  testWidgets(
      'subida clínica conserva vínculo elegido y confirma antes de enviar',
      (t) async {
    final repo = PhotosFake();
    await mountGallery(t, repo, 'clinical');
    await t.tap(find.byKey(const Key('photos-pick')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('photo-caption')), 'Clínica QA');
    final link = find.text('Vincular a un control (opcional)');
    await t.ensureVisible(link);
    await t.pumpAndSettle();
    expect(link.hitTestable(), findsOneWidget);
    await t.tap(link.hitTestable());
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Control ficticio'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('photos-share')));
    await t.pumpAndSettle();
    expect(repo.writes, 0);
    await t.tap(find.text('Compartir foto'));
    await t.pumpAndSettle();
    expect(repo.uploadedCategory, 'clinical');
    expect(repo.linkedControl, 'one');
    expect(repo.writes, 1);
  });
  testWidgets('borrado usa permiso del listado y exige confirmación',
      (t) async {
    final repo = PhotosFake()
      ..items.add({
        'photo_id': 'c',
        'caption': 'Clínica QA',
        'category': 'clinical',
        'can_delete': true
      });
    await mountGallery(t, repo, 'clinical');
    final button = find.text('Eliminar foto');
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pumpAndSettle();
    expect(repo.deleted, isEmpty);
    await t.tap(find.text('Eliminar'));
    await t.pumpAndSettle();
    expect(repo.deleted, ['c']);
    expect(find.byKey(const Key('photos-empty')), findsOneWidget);
  });
  test('recuperación distingue clínica de recuerdos', () {
    const a = (user: 'qa', patient: 'p', panel: 'gallery');
    const b = (user: 'qa', patient: 'p', panel: 'gallery:clinical');
    final photo = RecoveredPhoto(
        a, DateTime.now().add(const Duration(minutes: 1)), XFile.fromData(png));
    expect(canRestorePhoto(photo, a), isTrue);
    expect(canRestorePhoto(photo, b), isFalse);
  });
}
