import 'dart:typed_data';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/photos/photo_slideshow.dart';
import 'photos_test.dart' as shared;

class Slides extends shared.PhotosFake {
  Object? imageError;
  final seen = <String>[];
  @override
  Future<Uint8List> image(String p, String id, dynamic c,
      {String category = 'general'}) async {
    seen.add(id);
    if (imageError != null) throw imageError!;
    return shared.png;
  }
}

void main() {
  testWidgets('L2 error transitorio conserva foto y revocación la retira',
      (t) async {
    final repo = Slides();
    await t.pumpWidget(MaterialApp(
        home: PhotoSlideshow(
            patient: 'p',
            items: const [
              {'photo_id': 'f', 'caption': 'Recuerdo'}
            ],
            repository: repo,
            interval: const Duration(seconds: 1))));
    await t.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    repo.imageError = StateError('offline');
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    expect(find.textContaining('Conservamos la foto anterior'), findsOneWidget);
    repo.imageError = const ApiException(
        statusCode: 403, code: 'DENIED', message: 'No permitido');
    await t.tap(find.text('Reintentar recuerdo'));
    await t.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });
  for (final count in [0, 1, 3]) {
    testWidgets('L2 presentación con $count fotos, pausa y salida', (t) async {
      final repo = Slides();
      await t.pumpWidget(MaterialApp(
          home: Builder(
              builder: (ctx) => Scaffold(
                  body: TextButton(
                      onPressed: () =>
                          Navigator.of(ctx).push(MaterialPageRoute<void>(
                              builder: (_) => PhotoSlideshow(
                                  patient: 'p',
                                  items: [
                                    for (var i = 0; i < count; i++)
                                      {'photo_id': '$i', 'caption': 'Foto $i'}
                                  ],
                                  repository: repo,
                                  interval: const Duration(seconds: 1)))),
                      child: const Text('Abrir'))))));
      await t.tap(find.text('Abrir'));
      await t.pumpAndSettle();
      if (count == 0) {
        expect(find.text('No hay recuerdos disponibles.'), findsOneWidget);
      } else {
        await t.pump(const Duration(seconds: 1));
        await t.pumpAndSettle();
        expect(repo.seen.length, greaterThan(1));
        expect(repo.seen[1], count == 1 ? '0' : '1');
        await t.tap(find.text('Pausar presentación'));
        await t.pumpAndSettle();
        final before = repo.seen.length;
        await t.pump(const Duration(seconds: 2));
        expect(repo.seen.length, before);
      }
      await t.tap(find.text('Salir de presentación'));
      await t.pumpAndSettle();
      expect(find.text('Abrir'), findsOneWidget);
    });
  }
}
