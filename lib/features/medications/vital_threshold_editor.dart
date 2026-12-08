import '../../core/theme/labeled_field.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

class VitalThresholdEditor extends StatefulWidget {
  const VitalThresholdEditor(
      {super.key, required this.dio, required this.patientId});
  final Dio dio;
  final String patientId;
  @override
  State<VitalThresholdEditor> createState() => _ThresholdState();
}

class _ThresholdState extends State<VitalThresholdEditor> {
  final _cancel = CancelToken();
  final _fields = {
    for (final key in ['heart_min', 'heart_max', 'spo2_min', 'spo2_max'])
      key: TextEditingController()
  };
  bool _busy = true, _editable = false;
  String? _error;
  String get _path => '/patients/${widget.patientId}/vital-thresholds';
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _cancel.cancel();
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.dio
          .get<Map<String, dynamic>>(_path, cancelToken: _cancel);
      if (!mounted) return;
      for (final entry in _fields.entries) {
        entry.value.text = '${result.data![entry.key]}';
      }
      _editable = result.data!['can_edit'] == true;
    } catch (_) {
      if (mounted) {
        _error = 'No pudimos consultar los umbrales. Reintenta.';
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _save() async {
    final data = {
      for (final e in _fields.entries)
        e.key: double.tryParse(e.value.text.replaceAll(',', '.'))
    };
    if (data.values.any((v) => v == null || !v.isFinite)) {
      setState(() => _error = 'Escribe cuatro límites numéricos válidos.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.dio.put(_path, data: data, cancelToken: _cancel);
      if (mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          if (e is DioException &&
              [401, 403, 404].contains(e.response?.statusCode)) {
            _editable = false;
          }
          _error =
              'No pudimos guardar. Conservamos los límites; verifica el permiso y que cada mínimo sea menor que su máximo.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: const Text('Umbrales del círculo'),
          scrollable: true,
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text(
                'Orientativos, sin validación clínica. Deben revisarse para esta persona. No se aplican a lecturas anteriores.'),
            if (_busy) const LinearProgressIndicator(),
            if (_error != null) Text(_error!),
            for (final (key, label) in const [
              ('heart_min', 'Pulso mínimo (bpm)'),
              ('heart_max', 'Pulso máximo (bpm)'),
              ('spo2_min', 'Saturación mínima (%)'),
              ('spo2_max', 'Saturación máxima (%)')
            ]) ...[
              const SizedBox(height: 12),
              LabeledField(
                label: label,
                child: TextField(
                  key: Key(key),
                  controller: _fields[key],
                  enabled: !_busy && _editable,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                ),
              ),
            ],
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cerrar')),
            if (_error != null && !_editable)
              TextButton(
                  onPressed: _busy ? null : _load,
                  child: const Text('Reintentar consulta')),
            FilledButton(
                onPressed: _busy || !_editable ? null : _save,
                child: const Text('Guardar umbrales')),
          ]);
}
