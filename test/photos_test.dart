import 'dart:convert';
import 'dart:async';
import 'package:agecare_app/core/diagnostics/usage_events.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:agecare_app/features/photos/photo_recovery.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/core/domain/enums.dart';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/photos/photos_panel.dart';
import 'package:agecare_app/core/network/api_exception.dart';

final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aV1sAAAAASUVORK5CYII=');

class PhotosFake implements PhotoRepository {
  bool writer = true;
  bool supportsCategories = true;
  String? listedCategory, uploadedCategory, linkedControl;
  final deleted = <String>[];
  Object? error, memberError, uploadError;
  int writes = 0;
  final items = <Map<String, dynamic>>[];
  CancelToken? cancel;
  @override
  Future<Map<String, dynamic>> list(String p, CancelToken c,
      {String category = 'general'}) async {
    listedCategory = category;
    cancel = c;
    if (error != null) throw error!;
    return {
      'items': supportsCategories
          ? items
              .where((row) => (row['category'] ?? 'general') == category)
              .toList()
          : items,
      'can_upload': writer,
      if (supportsCategories) 'photo_categories': true,
      if (supportsCategories) 'category': category
    };
  }

  @override
  Future<Uint8List> image(String p, String id, CancelToken c,
          {String category = 'general'}) async =>
      png;
  @override
  Future<void> delete(String p, String id, CancelToken c) async {
    deleted.add(id);
    items.removeWhere((row) => row['photo_id'] == id);
  }

  @override
  Future<void> membership(String p, CancelToken c) async {
    if (memberError != null) throw memberError!;
  }

  @override
  Future<void> upload(String p, String caption, Uint8List bytes, CancelToken c,
      {ProgressCallback? progress,
      String category = 'general',
      String? controlId}) async {
    uploadedCategory = category;
    linkedControl = controlId;
    writes++;
    if (uploadError != null) throw uploadError!;
  }
}

class _LostPicker extends Fake implements ImagePicker {
  @override
  Future<LostDataResponse> retrieveLostData() async =>
      LostDataResponse(files: [XFile.fromData(png)]);
}

class _PhotoSession extends SessionController {
  @override
  Future<SessionUser?> build() async => SessionUser(
      id: 'qa-family',
      fullName: 'Usuario QA',
      email: 'qa@example.invalid',
      profile: RoleType.family,
      emailVerified: true);
}

void main() {
  testWidgets(
      'Android consume el marcador una vez y no recupera un archivo huérfano',
      (t) async {
    FlutterSecureStorage.setMockInitialValues({
      'circle_photo_picker_v1': jsonEncode({
        'patient': 'qa-circle',
        'user': 'qa-user',
        'panel': 'chat',
        'expires':
            DateTime.now().add(const Duration(minutes: 1)).toIso8601String(),
      })
    });
    final response = await recoverAndroidPhoto(picker: _LostPicker());
    expect(response.interrupted, isTrue);
    expect(response.photo?.destination,
        (patient: 'qa-circle', user: 'qa-user', panel: 'chat'));
    final orphan = await recoverAndroidPhoto(picker: _LostPicker());
    expect(orphan.interrupted, isTrue);
    expect(orphan.photo, isNull);
  });
  test('el borrador recuperado exige misma cuenta, ficha, sección y vigencia',
      () {
    const dest = (user: 'a', patient: 'p', panel: 'chat');
    final file = XFile.fromData(png);
    final live = RecoveredPhoto(
        dest, DateTime.now().add(const Duration(minutes: 1)), file);
    expect(canRestorePhoto(live, dest), isTrue);
    for (final other in [
      (user: 'b', patient: 'p', panel: 'chat'),
      (user: 'a', patient: 'otra', panel: 'chat'),
      (user: 'a', patient: 'p', panel: 'gallery')
    ]) {
      expect(canRestorePhoto(live, other), isFalse);
    }
    expect(canRestorePhoto(RecoveredPhoto(dest, DateTime(2000), file), dest),
        isFalse);
  });

  testWidgets('recuperar la selección solo prepara la vista previa autorizada',
      (t) async {
    final repo = PhotosFake();
    final scope = ProviderContainer(overrides: [
      sessionProvider.overrideWith(_PhotoSession.new),
      photoRepositoryProvider.overrideWithValue(repo),
      photoPickerProvider.overrideWithValue(({destination}) async =>
          throw StateError('No debe abrir el selector')),
      // La medición de uso tiene su propia prueba; aquí dejaría un temporizador.
      usageEnabledProvider.overrideWithValue(false),
      recoveredPhotoProvider.overrideWith((_) => RecoveredPhoto(
          (user: 'qa-family', patient: 'p', panel: 'gallery'),
          DateTime.now().add(const Duration(minutes: 1)),
          XFile.fromData(png))),
    ]);
    addTearDown(scope.dispose);
    await scope.read(sessionProvider.future);
    await t.pumpWidget(UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
            home: Scaffold(
                body: PhotosPanel(
                    patientId: 'p',
                    onAccessLost: () {},
                    onDraftChanged: (_) {})))));
    await t.pumpAndSettle();
    await t.tap(find.text('Recuperar foto seleccionada'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('photos-share')), findsOneWidget);
    expect(scope.read(recoveredPhotoProvider), isNull);
    expect(repo.writes, 0);
  });

  Future<void> mount(WidgetTester t, PhotosFake repo,
      {VoidCallback? lost, double? scale}) async {
    await t.pumpWidget(ProviderScope(
        overrides: [
          photoRepositoryProvider.overrideWithValue(repo),
          photoPickerProvider.overrideWithValue(({destination}) async => png)
        ],
        child: MaterialApp(
            builder: scale == null
                ? null
                : (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: child!),
            home: Scaffold(
                body: PhotosPanel(
                    patientId: 'fictional',
                    onAccessLost: lost ?? () {},
                    onDraftChanged: (_) {})))));
    await t.pumpAndSettle();
  }

  testWidgets(
      'al volver del selector se descarta un borrador si cambió el permiso',
      (t) async {
    final result = Completer<Uint8List?>();
    final repo = PhotosFake();
    await t.pumpWidget(ProviderScope(
        overrides: [
          photoRepositoryProvider.overrideWithValue(repo),
          photoPickerProvider
              .overrideWithValue(({destination}) => result.future),
        ],
        child: MaterialApp(
            home: Scaffold(
                body: PhotosPanel(
                    patientId: 'qa',
                    onAccessLost: () {},
                    onDraftChanged: (_) {})))));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('photos-pick')));
    await t.pump();
    repo.writer = false;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    result.complete(png);
    await t.pumpAndSettle();
    expect(find.textContaining('Solo familiares y cuidadores'), findsOneWidget);
    expect(find.byKey(const Key('photos-share')), findsNothing);
    expect(repo.writes, 0);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('descripción de foto completa a 360 px y escala $scale',
        (t) async {
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await mount(t, PhotosFake(), scale: scale);
      final pick = find.byKey(const Key('photos-pick'));
      await t.scrollUntilVisible(pick, 100,
          scrollable: find.byType(Scrollable).first);
      await t.pumpAndSettle();
      await t.tap(pick.hitTestable());
      await t.pumpAndSettle();
      final label = find.text('Descripción obligatoria');
      final field = find.byKey(const Key('photo-caption'));
      await t.scrollUntilVisible(label, 100,
          scrollable: find.byType(Scrollable).first);
      await t.pumpAndSettle();
      expect(label.hitTestable(), findsOneWidget);
      expect(field.hitTestable(), findsOneWidget);
      expect(t.getRect(field).top - t.getRect(label).bottom,
          greaterThanOrEqualTo(6));
      final paragraph = t.renderObject<RenderParagraph>(label);
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('solo lectores no seleccionan ni suben fotos', (t) async {
    final repo = PhotosFake()..writer = false;
    await mount(t, repo);
    expect(find.byKey(const Key('photos-pick')), findsNothing);
    expect(find.byKey(const Key('photos-empty')), findsOneWidget);
  });

  testWidgets('la galería muestra el pie y amplía solo bajo demanda',
      (t) async {
    final repo = PhotosFake()
      ..writer = false
      ..items.add({'photo_id': 'qa', 'caption': 'Foto de prueba'});
    await mount(t, repo);
    final zoom = find.byKey(const Key('gallery-zoom'));
    expect(find.text('Foto de prueba'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsNothing);
    await t.ensureVisible(zoom);
    await t.pumpAndSettle();
    expect(zoom.hitTestable(), findsOneWidget);
    await t.tap(zoom);
    await t.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.text('Foto de prueba'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('compartir permanece visible con teclado y formulario desplazado',
      (t) async {
    t.view.physicalSize = const Size(420, 850);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetViewInsets);
    await mount(t, PhotosFake());
    await t.tap(find.byKey(const Key('photos-pick')));
    await t.pumpAndSettle();
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    await t.pumpAndSettle();
    await t.drag(find.byType(Scrollable).first, const Offset(0, -400));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('photos-share')).hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('confirmación consentimiento y una carga incierta no se reenvía',
      (t) async {
    final repo = PhotosFake()..uploadError = ApiException.network();
    await mount(t, repo);
    await t.tap(find.byKey(const Key('photos-pick')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('photo-caption')), 'Foto ficticia');
    await t.ensureVisible(find.byKey(const Key('photos-share')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('photos-share')));
    await t.pumpAndSettle();
    expect(repo.writes, 0);
    await t.tap(find.text('Compartir foto').last);
    await t.pumpAndSettle();
    expect(repo.writes, 1);
    expect(find.textContaining('No pudimos confirmar la carga.').hitTestable(),
        findsOneWidget);
    expect(
        t
            .widget<ElevatedButton>(find.byKey(const Key('photos-share')))
            .onPressed,
        isNull);
  });
  testWidgets('vista previa permite cancelar o compartir con confirmación',
      (t) async {
    final repo = PhotosFake();
    await mount(t, repo);
    await t.tap(find.byKey(const Key('photos-pick')));
    await t.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    final cancel = find.text('Cancelar');
    await t.ensureVisible(cancel);
    await t.pumpAndSettle();
    expect(cancel.hitTestable(), findsOneWidget);
    await t.tap(cancel.hitTestable());
    await t.pumpAndSettle();
    expect(find.byKey(const Key('photos-share')), findsNothing);
    expect(repo.writes, 0);
    await t.tap(find.byKey(const Key('photos-pick')));
    await t.pumpAndSettle();
    await t.enterText(
        find.byKey(const Key('photo-caption')), 'Prueba ficticia');
    await t.tap(find.byKey(const Key('photos-share')));
    await t.pumpAndSettle();
    await t.tap(find.text('Compartir foto'));
    await t.pumpAndSettle();
    expect(repo.writes, 1);
    expect(find.text('Foto compartida.').hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('photos-share')), findsNothing);
  });

  testWidgets('retiro de membresía limpia selección y cancela consulta',
      (t) async {
    bool lost = false;
    final repo = PhotosFake();
    await mount(t, repo, lost: () => lost = true);
    await t.tap(find.byKey(const Key('photos-pick')));
    await t.pumpAndSettle();
    repo.error = repo.memberError = const ApiException(
        statusCode: 403, code: 'FORBIDDEN', message: 'Sin acceso');
    await t.ensureVisible(find.byKey(const Key('photos-refresh')));
    await t.tap(find.byKey(const Key('photos-refresh')));
    await t.pumpAndSettle();
    expect(lost, true);
    expect(find.byKey(const Key('photo-caption')), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
    expect(repo.cancel!.isCancelled, true);
  });
}
