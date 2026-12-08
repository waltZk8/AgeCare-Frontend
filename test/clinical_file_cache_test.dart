import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:agecare_app/features/controls/data/clinical_file_cache.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_filex/open_filex.dart';

void main() {
  late Directory temporary;
  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('age-d2-cache-');
  });
  tearDown(() async {
    if (await temporary.exists()) await temporary.delete(recursive: true);
  });
  test('abre solo en caché privada y borra al salir del círculo y de sesión',
      () async {
    final paths = <String>[];
    final cache = ClinicalFileCache(
        temporaryDirectory: () async => temporary,
        open: (path, type) async {
          paths.add(path);
          expect(await File(path).exists(), isTrue);
          return OpenResult(type: ResultType.noAppToOpen);
        });
    await cache.bindOwner('qa-owner');
    final lease = cache.lease('qa-owner', 'qa-circle');
    final result = await cache.open(
        lease, 'qa-file', 'application/pdf', Uint8List.fromList([1, 2, 3]));
    expect(result.type, ResultType.noAppToOpen);
    expect(paths.single.startsWith(temporary.path), isTrue);
    await cache.leaveCircle('qa-circle');
    expect(await File(paths.single).exists(), isFalse);
    await expectLater(cache.open(lease, 'old', 'application/pdf', Uint8List(1)),
        throwsStateError);
    await cache.open(cache.lease('qa-owner', 'another'), 'qa-file',
        'application/pdf', Uint8List(1));
    await cache.clear();
    expect(await File(paths.last).exists(), isFalse);
  });
  test('un cierre de sesión invalida escrituras pendientes antes de abrir',
      () async {
    var opens = 0;
    final cache = ClinicalFileCache(
        temporaryDirectory: () async => temporary,
        open: (_, __) async {
          opens++;
          return OpenResult();
        });
    await cache.bindOwner('qa');
    final pending = cache.open(
        cache.lease('qa', 'p'), 'qa-file', 'application/pdf', Uint8List(10));
    final refused = expectLater(pending, throwsStateError);
    await cache.clear();
    await refused;
    expect(opens, 0);
  });
  test('otra cuenta no reutiliza el permiso de apertura anterior', () async {
    final cache = ClinicalFileCache(
        temporaryDirectory: () async => temporary,
        open: (_, __) async => OpenResult());
    await cache.bindOwner('old');
    final lease = cache.lease('old', 'p');
    await cache.bindOwner('new');
    await expectLater(cache.open(lease, 'x', 'application/pdf', Uint8List(1)),
        throwsStateError);
    await expectLater(
        cache.open(cache.lease('new', 'p'), '../escape', 'application/pdf',
            Uint8List(1)),
        throwsStateError);
  });
  test('selector limita bytes reales y limpia los temporales de la librería',
      () async {
    var cleared = 0;
    final cache = ClinicalFileCache(
        temporaryDirectory: () async => temporary,
        pick: () async => FilePickerResult([
              PlatformFile(
                  name: 'qa.pdf',
                  size: 1,
                  readStream: Stream.value(Uint8List(maxClinicalFile + 1)))
            ]),
        clearPicker: () async {
          cleared++;
        });
    await cache.bindOwner('qa');
    await expectLater(
        cache.pick(cache.lease('qa', 'p')), throwsFormatException);
    expect(cleared, greaterThanOrEqualTo(2));
  });
  test('lee PDF y DOCX de un proveedor sin tamaño informado', () async {
    for (final name in ['documento.pdf', 'documento.docx']) {
      final bytes = Uint8List.fromList([1, 2, 3]);
      final cache = ClinicalFileCache(
          temporaryDirectory: () async => temporary,
          pick: () async => FilePickerResult([
                PlatformFile(
                    name: name, size: 0, readStream: Stream.value(bytes))
              ]));
      await cache.bindOwner('qa');
      final selected = await cache.pick(cache.lease('qa', 'p'));
      expect(selected?.name, name);
      expect(selected?.bytes, bytes);
    }
  });
  test('informa el fallo del proveedor de archivos', () async {
    final cache = ClinicalFileCache(
        temporaryDirectory: () async => temporary,
        pick: () async =>
            throw const FileSystemException('Proveedor no disponible'));
    await cache.bindOwner('qa');
    await expectLater(
        cache.pick(cache.lease('qa', 'p')),
        throwsA(isA<FormatException>().having(
            (error) => error.message, 'mensaje', contains('Descargas'))));
  });
  test('no entrega al usuario nuevo una selección que terminó tarde', () async {
    final result = Completer<FilePickerResult?>();
    final cache = ClinicalFileCache(
        temporaryDirectory: () async => temporary, pick: () => result.future);
    await cache.bindOwner('old');
    final pending = cache.pick(cache.lease('old', 'p'));
    final rejected = expectLater(pending, throwsStateError);
    await cache.bindOwner('new');
    result.complete(FilePickerResult(
        [PlatformFile(name: 'qa.pdf', size: 1, bytes: Uint8List(1))]));
    await rejected;
  });
  test('manifiesto elimina permisos de lectura sin retirar cámara y micrófono',
      () {
    final xml =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    for (final permission in [
      'READ_EXTERNAL_STORAGE',
      'READ_MEDIA_IMAGES',
      'READ_MEDIA_VIDEO',
      'READ_MEDIA_AUDIO'
    ]) {
      final matches = RegExp(
              '<uses-permission[^>]*android:name="android.permission.$permission"[^>]*>')
          .allMatches(xml);
      expect(matches, isNotEmpty, reason: permission);
      expect(
          matches.every((m) => m[0]!.contains('tools:node="remove"')), isTrue,
          reason: permission);
    }
    expect(xml, contains('android.permission.CAMERA'));
    expect(xml, contains('android.permission.RECORD_AUDIO'));
  });
}
