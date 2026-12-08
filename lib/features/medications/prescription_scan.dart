import '../../core/theme/action_feedback_layout.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import '../photos/photo_recovery.dart' show privatePhotoCapture;

class PrescriptionDraft {
  const PrescriptionDraft(this.raw, this.fields);
  final String raw;
  final Map<String, dynamic> fields;
}

/// Only explicitly labelled blocks are proposed; no inferred doses or intervals.
List<Map<String, dynamic>> parsePrescription(String text) {
  if (text.length > 20000) {
    throw const FormatException('Text too long');
  }
  final result = <Map<String, dynamic>>[];
  Map<String, dynamic>? block;
  final seen = <String>{};
  for (final line in text.split(RegExp(r'\r?\n'))) {
    final match = RegExp(r'^\s*(Medicamento|Dosis|Horarios?)\s*:\s*(.*?)\s*$',
            caseSensitive: false)
        .firstMatch(line);
    if (match == null) continue;
    final label = match[1]!.toLowerCase(), value = match[2]!;
    if (label == 'medicamento') {
      block = {
        'name': value.length <= 120 ? value : '',
        'dose': '',
        'times': <String>[],
        'days_of_week': <int>[],
        'instructions': ''
      };
      result.add(block);
      seen.clear();
      continue;
    }
    if (block == null) continue;
    final key = label == 'dosis' ? 'dose' : 'times';
    if (!seen.add(key)) {
      block[key] = key == 'dose' ? '' : <String>[];
      continue;
    }
    if (key == 'dose') {
      block[key] = value.length <= 120 ? value : '';
    } else {
      final hours = value.split(RegExp(r'[,;]')).map((h) => h.trim()).toList();
      block[key] = hours.isNotEmpty &&
              hours.length <= 8 &&
              hours.toSet().length == hours.length &&
              hours.every(
                  (h) => RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(h))
          ? hours
          : <String>[];
    }
  }
  return result;
}

abstract interface class PrescriptionOcr {
  Future<String> read(String path);
  Future<void> close();
}

class DevicePrescriptionOcr implements PrescriptionOcr {
  final _reader = TextRecognizer(script: TextRecognitionScript.latin);
  bool _closed = false;
  @override
  Future<String> read(String path) async =>
      (await _reader.processImage(InputImage.fromFilePath(path))).text;
  @override
  Future<void> close() async {
    if (!_closed) {
      _closed = true;
      await _reader.close();
    }
  }
}

final prescriptionOcrFactoryProvider =
    Provider<PrescriptionOcr Function()>((_) => DevicePrescriptionOcr.new);
final prescriptionCameraProvider = Provider<Future<String?> Function()>(
    (_) => () => privatePhotoCapture(() async {
          final file = await ImagePicker().pickImage(
              source: ImageSource.camera,
              maxWidth: 2000,
              maxHeight: 2000,
              imageQuality: 85,
              requestFullMetadata: false);
          return file?.path;
        }));

class PrescriptionScanScreen extends ConsumerStatefulWidget {
  const PrescriptionScanScreen({super.key});
  @override
  ConsumerState<PrescriptionScanScreen> createState() => _ScanState();
}

class _ScanState extends ConsumerState<PrescriptionScanScreen>
    with WidgetsBindingObserver {
  int _epoch = 0;
  bool _busy = false, _capturing = false, _leaving = false;
  String _raw = '';
  String? _error;
  int? _selected;
  List<Map<String, dynamic>> _suggestions = [];
  PrescriptionOcr? _reader;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  Future<void> _release() async {
    final reader = _reader;
    _reader = null;
    if (reader != null) {
      try {
        await reader.close().timeout(const Duration(seconds: 2));
      } catch (_) {/* Do not trap navigation. */}
    }
  }

  Future<void> _scan() async {
    if (_busy) return;
    final e = ++_epoch;
    setState(() {
      _busy = true;
      _capturing = true;
      _error = null;
    });
    PrescriptionOcr? reader;
    try {
      final path = await ref.read(prescriptionCameraProvider)();
      _capturing = false;
      if (!mounted || e != _epoch || path == null) return;
      reader = ref.read(prescriptionOcrFactoryProvider)();
      _reader = reader;
      final text = await reader.read(path).timeout(const Duration(seconds: 30));
      if (!mounted || e != _epoch) return;
      final suggestions = parsePrescription(text);
      setState(() {
        _raw = text;
        _suggestions = suggestions;
        _selected = null;
        _error = text.trim().isEmpty
            ? 'No se reconoció texto. Reintenta la foto o usa el formulario manual.'
            : null;
      });
    } catch (_) {
      if (mounted && e == _epoch) {
        setState(() => _error =
            'No pudimos reconocer la receta. Revisa el permiso de cámara; puedes reintentar o salir y completarla manualmente. Conservamos la lectura anterior.');
      }
    } finally {
      if (reader != null && identical(_reader, reader)) {
        await _release();
      }
      if (mounted && e == _epoch) {
        setState(() {
          _busy = false;
          _capturing = false;
        });
      }
    }
  }

  void _review({bool manual = false}) {
    if (_busy) return;
    final fields = manual
        ? <String, dynamic>{
            'name': '',
            'dose': '',
            'times': <String>[],
            'days_of_week': <int>[],
            'instructions': ''
          }
        : Map<String, dynamic>.from(_suggestions[_selected!]);
    Navigator.of(context).pop(PrescriptionDraft(_raw, fields));
  }

  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;
    try {
      if (_busy || _raw.isNotEmpty) {
        final discard = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
                    title: const Text('Salir de la lectura de receta'),
                    content: const Text(
                        'La lectura no está guardada. ¿Descartar y volver a medicamentos?'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Seguir revisando')),
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Descartar lectura'))
                    ]));
        if (discard != true || !mounted) return;
      }
      if (mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      _leaving = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _busy && !_capturing) {
      ++_epoch;
      setState(() {
        _busy = false;
        _error =
            'Lectura interrumpida al salir de la app. Reintenta cuando puedas revisar la receta.';
      });
      unawaited(_release());
    }
  }

  @override
  void dispose() {
    ++_epoch;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_busy && _raw.isEmpty,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) {
            unawaited(_leave());
          }
        },
        child: Scaffold(
            appBar: AppBar(
                title: const Text('Digitalizar receta'),
                leading: IconButton(
                    onPressed: _leave,
                    icon: const Icon(Icons.arrow_back),
                    tooltip: 'Volver a medicamentos')),
            body: ActionFeedbackLayout(
                message: _error,
                body: ListView(padding: const EdgeInsets.all(20), children: [
                  const Text('Sugerencia automática, revisar con el médico',
                      style: TextStyle(fontSize: 22)),
                  const Text('Lectura orientativa, sin validación clínica.'),
                  const Text(
                      'La imagen se procesa en este dispositivo. No se envía al servidor. Nada se guarda hasta revisar y confirmar el formulario de medicamentos.'),
                  FilledButton.icon(
                      onPressed: _busy ? null : _scan,
                      icon: const Icon(Icons.camera_alt),
                      label: const Text('Fotografiar receta')),
                  if (_busy) const LinearProgressIndicator(),
                  if (_raw.isNotEmpty) ...[
                    const Text('Texto reconocido (puede contener errores):'),
                    SelectableText(_raw),
                    const SizedBox(height: 12),
                    if (_suggestions.isNotEmpty)
                      DropdownButtonFormField<int>(
                          isExpanded: true,
                          initialValue: _selected,
                          decoration:
                              const InputDecoration(labelText: 'Medicamento'),
                          items: [
                            for (var i = 0; i < _suggestions.length; i++)
                              DropdownMenuItem(
                                  value: i,
                                  child: Text(
                                      '${i + 1}: ${_suggestions[i]['name']}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis))
                          ],
                          onChanged: _busy
                              ? null
                              : (v) => setState(() => _selected = v)),
                    if (_suggestions.isEmpty)
                      const Text(
                          'No se pudo identificar una indicación explícita. Completa los campos manualmente; no se deducen dosis ni horarios.'),
                    FilledButton(
                        onPressed:
                            _busy || _selected == null ? null : () => _review(),
                        child: const Text('Revisar medicamento seleccionado')),
                  ],
                  OutlinedButton(
                      onPressed: _busy ? null : () => _review(manual: true),
                      child: const Text('Completar manualmente')),
                  const Text(
                      'Si hay varios medicamentos, revisa y guarda uno por vez. La lectura no decide la duración ni los días de tratamiento.'),
                ]))),
      );
}
