import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/photos/photos_panel.dart';
import 'package:agecare_app/core/network/api_exception.dart';

final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aV1sAAAAASUVORK5CYII=');

class PhotosFake implements PhotoRepository {
  bool writer = true;
  Object? error, memberError, uploadError;
  int writes = 0;
  final items = <Map<String, dynamic>>[];
  CancelToken? cancel;
  @override
  Future<Map<String, dynamic>> list(String p, CancelToken c) async {
    cancel = c;
    if (error != null) throw error!;
    return {'items': items, 'can_upload': writer};
  }

  @override
  Future<Uint8List> image(String p, String id, CancelToken c) async => png;
  @override
  Future<void> membership(String p, CancelToken c) async {
    if (memberError != null) throw memberError!;
  }

  @override
  Future<void> upload(
      String p, String caption, Uint8List bytes, CancelToken c) async {
    writes++;
    if (uploadError != null) throw uploadError!;
  }
}

void main() {
  Future<void> mount(WidgetTester t, PhotosFake repo,
      {VoidCallback? lost}) async {
    await t.pumpWidget(ProviderScope(
        overrides: [
          photoRepositoryProvider.overrideWithValue(repo),
          photoPickerProvider.overrideWithValue(() async => png)
        ],
        child: MaterialApp(
            home: Scaffold(
                body: PhotosPanel(
                    patientId: 'fictional',
                    onAccessLost: lost ?? () {},
                    onDraftChanged: (_) {})))));
    await t.pumpAndSettle();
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
    expect(
        t
            .widget<ElevatedButton>(find.byKey(const Key('photos-share')))
            .onPressed,
        isNull);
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
