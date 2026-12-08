import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

const maxClinicalFile = 5 * 1024 * 1024;

class FileLease {
  FileLease(this.owner, this.patient, this.generation, this.circle);
  final String owner, patient;
  final int generation, circle;
}

class ChosenClinicalFile {
  ChosenClinicalFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

final clinicalFileCacheProvider = Provider<ClinicalFileCache>((ref) {
  final cache = ClinicalFileCache();
  ref.onDispose(() {
    unawaited(cache.clear());
  });
  return cache;
});

/// Only app-private cache paths are ever given to an external viewer.
class ClinicalFileCache {
  ClinicalFileCache(
      {Future<Directory> Function()? temporaryDirectory,
      Future<OpenResult> Function(String, String)? open,
      Future<FilePickerResult?> Function()? pick,
      Future<void> Function()? clearPicker})
      : _temporary = temporaryDirectory ?? getTemporaryDirectory,
        _open = open ?? ((path, type) => OpenFilex.open(path, type: type)),
        _pick = pick ??
            (() => FilePicker.platform.pickFiles(
                // Some Android providers report application/octet-stream or
                // no size. Read bounded bytes and let the server verify structure.
                type: FileType.any,
                withReadStream: true,
                withData: false)),
        _clearPicker = clearPicker ??
            (() async {
              if (Platform.isAndroid || Platform.isIOS) {
                final ok = await FilePicker.platform.clearTemporaryFiles();
                if (ok == false) {
                  throw const FileSystemException(
                      'No se pudo limpiar el selector.');
                }
              }
            }),
        _enabled =
            temporaryDirectory != null || Platform.isAndroid || Platform.isIOS;
  final Future<Directory> Function() _temporary;
  final Future<OpenResult> Function(String, String) _open;
  final Future<FilePickerResult?> Function() _pick;
  final Future<void> Function() _clearPicker;
  final bool _enabled;
  Directory? _root;
  String? _owner;
  int _generation = 0;
  final _circles = <String, int>{};
  Future<void> _ready = Future.value();
  bool _cleanOK = true, _picking = false, _bound = false;

  static String _segment(String value) {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,80}$').hasMatch(value)) {
      throw StateError('Identificador de archivo no válido.');
    }
    return value;
  }

  Future<Directory> _directory() async => _root ??=
      Directory('${(await _temporary()).path}/agecare_clinical_files');
  Future<bool> _cleanup(Future<void> Function() task) {
    final job = _ready.then((_) async {
      if (_enabled) {
        await task();
      }
      _cleanOK = true;
    });
    _ready = job.catchError((Object _) {
      _cleanOK = false;
    });
    return job.then((_) => true, onError: (Object _) => false);
  }

  Future<bool> bindOwner(String? owner) {
    if (_bound && owner == _owner && _cleanOK) {
      return Future.value(true);
    }
    _bound = true;
    _owner = owner;
    _generation++;
    _circles.clear();
    return _cleanup(() async {
      final dir = await _directory();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
      await _clearPicker();
    });
  }

  Future<bool> clear() {
    _owner = null;
    _generation++;
    _circles.clear();
    return _cleanup(() async {
      final dir = await _directory();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
      await _clearPicker();
    });
  }

  Future<bool> leaveCircle(String patient) {
    _circles[patient] = (_circles[patient] ?? 0) + 1;
    final owner = _owner;
    return _cleanup(() async {
      if (owner != null) {
        final dir = Directory(
            '${(await _directory()).path}/${_segment(owner)}/${_segment(patient)}');
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      }
      await _clearPicker();
    });
  }

  FileLease lease(String owner, String patient) {
    if (owner != _owner) {
      throw StateError('La sesión cambió.');
    }
    return FileLease(_segment(owner), _segment(patient), _generation,
        _circles[patient] ?? 0);
  }

  bool valid(FileLease lease) =>
      _owner == lease.owner &&
      _generation == lease.generation &&
      (_circles[lease.patient] ?? 0) == lease.circle;
  void _check(FileLease lease) {
    if (!valid(lease)) {
      throw StateError('La sesión o el acceso al círculo cambió.');
    }
  }

  Future<ChosenClinicalFile?> pick(FileLease lease) async {
    if (_picking) {
      throw StateError('Ya hay una selección de archivo en curso.');
    }
    _check(lease);
    _picking = true;
    try {
      final result = await _pick();
      _check(lease);
      if (result == null) {
        return null;
      }
      if (result.files.length != 1) {
        throw const FormatException('Selecciona un solo archivo.');
      }
      final file = result.files.single;
      if (!RegExp(r'\.(jpe?g|png|webp|pdf|docx)$', caseSensitive: false)
          .hasMatch(file.name)) {
        throw const FormatException(
            'Elige JPG, PNG, WebP, PDF sin clave o DOCX sin macros.');
      }
      if (file.size > maxClinicalFile) {
        throw const FormatException('Selecciona un archivo de hasta 5 MB.');
      }
      final output = BytesBuilder(copy: false);
      final stream = file.readStream ??
          (file.path != null
              ? File(file.path!).openRead()
              : file.bytes != null
                  ? Stream.value(file.bytes!)
                  : null);
      if (stream == null) {
        throw const FormatException(
            'No pudimos leer el archivo. Selecciónalo otra vez.');
      }
      await for (final bytes in stream) {
        _check(lease);
        if (output.length + bytes.length > maxClinicalFile) {
          throw const FormatException('Selecciona un archivo de hasta 5 MB.');
        }
        output.add(bytes);
      }
      _check(lease);
      if (output.isEmpty) {
        throw const FormatException('El archivo está vacío.');
      }
      return ChosenClinicalFile(file.name, output.takeBytes());
    } on FormatException {
      rethrow;
    } on StateError {
      rethrow;
    } catch (_) {
      throw const FormatException(
          'No pudimos leer lo seleccionado. Usa otro proveedor o copia el archivo a Descargas.');
    } finally {
      try {
        await _clearPicker();
      } catch (_) {
        throw const FormatException(
            'No pudimos limpiar el archivo temporal. Vuelve a intentar la selección.');
      } finally {
        _picking = false;
      }
    }
  }

  Future<OpenResult> open(
      FileLease lease, String id, String media, Uint8List bytes) async {
    _check(lease);
    if (bytes.length > maxClinicalFile) {
      throw const FormatException('El archivo supera los 5 MB.');
    }
    final extension = switch (media) {
      'image/jpeg' => '.jpg',
      'application/pdf' => '.pdf',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document' =>
        '.docx',
      _ => throw const FormatException('Formato no admitido.')
    };
    await _ready;
    _check(lease);
    if (!_cleanOK) {
      throw StateError(
          'No pudimos limpiar los archivos temporales. Reintenta antes de abrir documentos.');
    }
    final dir = Directory(
        '${(await _directory()).path}/${lease.owner}/${lease.patient}');
    File? file;
    try {
      await dir.create(recursive: true);
      _check(lease);
      file = File('${dir.path}/${_segment(id)}$extension');
      await file.writeAsBytes(bytes, flush: true);
      _check(lease);
      return await _open(file.path, media);
    } finally {
      if (!valid(lease) && file != null && await file.exists()) {
        await file.delete();
      }
    }
  }
}
