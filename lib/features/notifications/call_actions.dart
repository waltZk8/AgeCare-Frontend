import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/providers/core_providers.dart';
import '../../core/theme/labeled_field.dart';

final dialNumberProvider = Provider<Future<bool> Function(Uri)>(
    (_) => (uri) => launchUrl(uri, mode: LaunchMode.externalApplication));
final caregiverContactsProvider =
    Provider<Future<List<dynamic>> Function(String, CancelToken)>((ref) =>
        (p, c) async => (await ref
                .read(apiClientProvider)
                .dio
                .get<Map<String, dynamic>>('/patients/$p/caregiver-contacts',
                    cancelToken: c))
            .data!['items'] as List<dynamic>);
const _country = String.fromEnvironment('AGECARE_COUNTRY', defaultValue: 'CL');
const _custom = String.fromEnvironment('AGECARE_EMERGENCY_NUMBER');
Map<String, String> emergencyNumbers(String country,
        {String custom = _custom}) =>
    country.toUpperCase() == 'CL'
        ? {'133': 'Carabineros', '131': 'Ambulancia', '132': 'Bomberos'}
        : RegExp(r'^\d{2,6}$').hasMatch(custom)
            ? {custom: 'Emergencias'}
            : {};

class CallActions extends ConsumerStatefulWidget {
  const CallActions(
      {super.key, this.patient, this.beforeDial, this.country = _country});
  final String? patient;
  final VoidCallback? beforeDial;
  final String country;
  @override
  ConsumerState<CallActions> createState() => _CallsState();
}

class _CallsState extends ConsumerState<CallActions> {
  final _cancel = CancelToken();
  List<dynamic> _contacts = [];
  String? _error;
  bool _busy = false;
  late final _numbers = emergencyNumbers(widget.country);
  late String? _number = _numbers.keys.firstOrNull;
  @override
  void initState() {
    super.initState();
    if (widget.patient != null) _load();
  }

  Future<void> _load() async {
    try {
      final rows =
          await ref.read(caregiverContactsProvider)(widget.patient!, _cancel);
      if (mounted) setState(() => _contacts = rows);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'No pudimos consultar el teléfono de la cuidadora. Emergencias sigue disponible.');
      }
    }
  }

  Future<void> _dial(String number) async {
    if (_busy) return;
    final clean = number.replaceAll(RegExp(r'[\s()-]'), '');
    if (!RegExp(r'^\+?\d{2,15}$').hasMatch(clean)) {
      setState(() =>
          _error = 'El teléfono cargado no es válido. Usa el marcador manual.');
      return;
    }
    widget.beforeDial?.call();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ok = await ref
          .read(dialNumberProvider)(Uri(scheme: 'tel', path: clean))
          .timeout(const Duration(seconds: 3));
      if (!ok) throw StateError('dial');
    } catch (_) {
      if (mounted) {
        setState(() =>
            _error = 'No pudimos abrir el marcador. Marca $clean manualmente.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _cancel.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text(
            'Abre el marcador; debes confirmar la llamada en el teléfono.'),
        for (final entry in _contacts) ...[
          const SizedBox(height: 8),
          FilledButton.tonal(
              onPressed: _busy ? null : () => _dial(entry['phone'] as String),
              child: Text('Llamar a la cuidadora: ${entry['name']}')),
        ],
        const SizedBox(height: 12),
        if (_numbers.isNotEmpty) ...[
          LabeledField(
            label: 'Servicio de emergencia',
            child: DropdownButtonFormField<String>(
                isExpanded: true,
                isDense: false,
                itemHeight: null,
                initialValue: _number,
                items: [
                  for (final e in _numbers.entries)
                    DropdownMenuItem(
                        value: e.key, child: Text('${e.key} · ${e.value}'))
                ],
                onChanged: _busy ? null : (v) => setState(() => _number = v)),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
              onPressed:
                  _busy || _number == null ? null : () => _dial(_number!),
              icon: const Icon(Icons.call),
              label: const Text('Llamar a emergencias')),
        ] else
          const Text(
              'Configura el número de emergencias de tu país antes de usar esta acción.'),
        if (_error != null) Text(_error!),
      ]);
}
