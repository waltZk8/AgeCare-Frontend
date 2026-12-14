import '../../core/theme/section_widgets.dart';
import '../../core/domain/enums.dart';
import '../auth/presentation/providers/session_provider.dart';
import '../../core/router/section_back_scope.dart';
import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/config/app_config.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/providers/core_providers.dart';
import '../../core/utils/request_id.dart';
import '../assistant/ask_about_button.dart';
import 'vitals_dashboard.dart';

export 'vitals_dashboard.dart' show vitalLabel, vitalSourceLabel;

abstract interface class VitalsRepository {
  Future<Map<String, dynamic>> load(
      String patient, bool history, int page, CancelToken cancel);
  Future<void> ingest(
      String patient, Map<String, dynamic> batch, CancelToken cancel);
  Future<void> membership(String patient, CancelToken cancel);
}

final vitalsRepositoryProvider =
    Provider<VitalsRepository>((ref) => ApiVitalsRepository(ref));

class ApiVitalsRepository implements VitalsRepository {
  final Ref ref;
  ApiVitalsRepository(this.ref);
  @override
  Future<Map<String, dynamic>> load(
      String p, bool history, int page, CancelToken c) async {
    if (!history) {
      try {
        return await guardApiCall(() async => (await ref
                .read(apiClientProvider)
                .dio
                .get<Map<String, dynamic>>('/patients/$p/vitals/summary',
                    queryParameters: {'days': 7},
                    options: Options(extra: {ApiClient.optionalEndpoint: true}),
                    cancelToken: c))
            .data!);
      } on ApiException catch (error) {
        if (error.statusCode != 404) rethrow;
      }
    }
    return guardApiCall(() async => (await ref
            .read(apiClientProvider)
            .dio
            .get<Map<String, dynamic>>(
                '/patients/$p/vitals${history ? '' : '/latest'}',
                queryParameters: {'page': page},
                cancelToken: c))
        .data!);
  }

  @override
  Future<void> ingest(String p, Map<String, dynamic> batch, CancelToken c) =>
      guardApiCall(() async {
        await ref
            .read(apiClientProvider)
            .dio
            .post('/patients/$p/vitals/batch', data: batch, cancelToken: c);
      });
  @override
  Future<void> membership(String p, CancelToken c) => guardApiCall(() async {
        await ref
            .read(apiClientProvider)
            .dio
            .get('/patients/$p', cancelToken: c);
      });
}

class VitalsPanel extends ConsumerStatefulWidget {
  final String patientId;
  final bool isElder;
  final VoidCallback onAccessLost;
  final ValueChanged<bool> onDraftChanged;
  const VitalsPanel(
      {super.key,
      required this.patientId,
      this.isElder = false,
      required this.onAccessLost,
      required this.onDraftChanged});
  @override
  ConsumerState<VitalsPanel> createState() => _VitalsState();
}

class _VitalsState extends ConsumerState<VitalsPanel>
    with WidgetsBindingObserver {
  final _cancel = CancelToken();
  late final VitalsRepository _repo;
  bool _busy = false, _history = false, _canSimulate = false, _lost = false;
  int _page = 1;
  bool _hasSummary = false;
  Map<String, dynamic>? _data, _pending;
  String? _message;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _repo = ref.read(vitalsRepositoryProvider);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancel.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _failure(Object e) async {
    if (!mounted) return;
    if (e is ApiException && [401, 403, 404].contains(e.statusCode)) {
      _data = null;
      _canSimulate = false;
      try {
        await _repo.membership(widget.patientId, _cancel);
        if (mounted) {
          _message =
              'El módulo no está disponible en este servidor o no tienes permiso.';
        }
      } catch (check) {
        if (!mounted) return;
        if (check is ApiException &&
            [401, 403, 404].contains(check.statusCode)) {
          _lost = true;
          _pending = null;
          widget.onDraftChanged(false);
          widget.onAccessLost();
        } else {
          _message = 'No pudimos comprobar el acceso. Reintenta con conexión.';
        }
      }
    } else {
      _message = e is ApiException
          ? e.message
          : 'No pudimos completar la consulta. Reintenta con conexión.';
    }
  }

  Future<void> _load() async {
    if (_busy || _lost) return;
    setState(() {
      _busy = true;
      _data = null;
      _canSimulate = false;
    });
    try {
      final data = await _repo.load(widget.patientId, _history, _page, _cancel);
      if (!mounted) return;
      _data = data;
      if (!_history) {
        _hasSummary = data['summary'] is Map<String, dynamic>;
        _canSimulate =
            AppConfig.useWearableSimulator && data['can_simulate'] == true;
      }
    } catch (e) {
      await _failure(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    if (_busy || !_canSimulate || _lost) return;
    _pending ??= {
      'source': 'simulator',
      'readings': [
        for (int i = 0; i < 4; i++)
          for (final kind in ['heart_rate', 'spo2', 'steps'])
            {
              'client_id': newRequestId(),
              'type': kind,
              'value': switch (kind) {
                'heart_rate' => 72 + i,
                'spo2' => 98,
                _ => 1000 + 50 * i
              },
              'measured_at': DateTime.now()
                  .toUtc()
                  .subtract(Duration(minutes: 3 - i))
                  .toIso8601String()
            }
      ]
    };
    widget.onDraftChanged(true);
    setState(() => _busy = true);
    try {
      await _repo.ingest(widget.patientId, _pending!, _cancel);
      if (!mounted) return;
      _pending = null;
      widget.onDraftChanged(false);
      _message =
          'Muestras de prueba recibidas. No son mediciones de una persona.';
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException && [400, 422, 429].contains(e.statusCode)) {
        _pending = null;
        widget.onDraftChanged(false);
      }
      await _failure(e);
      if (_pending != null) {
        _message =
            'No pudimos confirmar la ingesta. Reintenta el mismo lote para evitar duplicados.';
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && !_lost) await _load();
  }

  final _views = <bool>[];
  Future<void> _selectHistory(bool value) async {
    if (_busy || value == _history) return;
    _views.remove(value);
    _views.add(_history);
    _history = value;
    _page = 1;
    await _load();
  }

  Future<void> _backHistory() async {
    _history = _views.removeLast();
    _page = 1;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = (_data?['items'] as List?) ?? [];
    final summary = _history ? null : _data?['summary'];
    final hasDashboard = summary is Map<String, dynamic>;
    final hasSimulatedReadings = hasDashboard &&
        (items.whereType<Map<String, dynamic>>().any((row) =>
                row['source'] == 'simulator' &&
                (!widget.isElder || row['type'] != 'steps')) ||
            summary.entries.any((entry) {
              final sign = entry.value;
              if (sign is! Map<String, dynamic>) return false;
              if (!widget.isElder) return sign['has_simulated'] == true;
              if (entry.key != 'steps') return false;
              final today = vitalSummaryToday(sign);
              return today?['total'] != null && today?['source'] == 'simulator';
            }));
    final samplesByType = <(String, String), List<double>>{};
    if (_history) {
      for (final row in items.whereType<Map<String, dynamic>>()) {
        final kind = row['type'];
        final unit = row['unit'];
        final value = row['value'];
        if (kind is String &&
            unit is String &&
            value is num &&
            value.isFinite) {
          final series = samplesByType
              .putIfAbsent((kind, vitalUnit(kind, unit)), () => []);
          if (series.length < 7) series.add(value.toDouble());
        }
      }
    }
    final doctor =
        ref.watch(sessionProvider).valueOrNull?.profile == RoleType.doctor;
    return SectionBackHandler(
        enabled: _views.isNotEmpty,
        onBack: _backHistory,
        child: ListView(padding: const EdgeInsets.all(20), children: [
          Row(children: [
            Expanded(
                child: SectionHeading(
                    title: doctor
                        ? 'Signos vitales'
                        : hasDashboard
                            ? 'Monitoreo'
                            : 'Monitoreo de prueba',
                    icon: Icons.monitor_heart_outlined,
                    tone: SectionTone.health,
                    compact: true)),
            IconButton(
                key: const Key('vitals-refresh'),
                tooltip: 'Actualizar monitoreo',
                onPressed: _busy ? null : _load,
                icon: const Icon(Icons.refresh))
          ]),
          Text(
              hasDashboard
                  ? '${hasSimulatedReadings ? 'SIMULACIÓN — Este panel incluye datos de prueba. ' : ''}'
                      'Lecturas sin validación clínica. Las referencias generales orientan y no son una indicación médica.'
                  : items.any((row) =>
                          row['source'] != null && row['source'] != 'simulator')
                      ? 'Entradas manuales o de reloj sin validación clínica. Los avisos son orientativos.'
                      : items.isEmpty && doctor
                          ? 'Las lecturas que lleguen mostrarán su origen.'
                          : 'SIMULACIÓN — No hay un wearable real conectado a Spike. Estos datos no describen la salud de una persona ni generan un semáforo clínico.',
              key: const Key('vitals-provenance')),
          Wrap(spacing: 12, children: [
            TextButton(
                key: const Key('vitals-latest'),
                onPressed: _busy
                    ? null
                    : () {
                        _selectHistory(false);
                      },
                child: const Text('Últimas muestras')),
            TextButton(
                key: const Key('vitals-history'),
                onPressed: _busy
                    ? null
                    : () {
                        _selectHistory(true);
                      },
                child: Text(_hasSummary
                    ? 'Historial'
                    : doctor
                        ? 'Historial de signos vitales'
                        : 'Historial de prueba'))
          ]),
          if (_busy) const LinearProgressIndicator(),
          if (_message != null)
            Text(_message!, key: const Key('vitals-feedback')),
          if (_data == null && !_busy)
            TextButton(onPressed: _load, child: const Text('Reintentar')),
          if (_canSimulate && !doctor)
            ElevatedButton(
                key: const Key('vitals-simulate'),
                onPressed: _busy ? null : _send,
                child: Text(_pending == null
                    ? 'Generar muestras de prueba'
                    : 'Reintentar el mismo lote')),
          if (!hasDashboard && _data != null && items.isEmpty && !_busy)
            Text(
                doctor
                    ? 'Aún no hay lecturas del reloj.'
                    : 'Todavía no hay muestras.',
                key: const Key('vitals-empty'))
          else if (!hasDashboard &&
              doctor &&
              _data != null &&
              !items.any((row) => row['source'] == 'wearable'))
            const Text('Aún no hay lecturas del reloj.'),
          for (final MapEntry(key: (kind, unit), value: newestFirst)
              in samplesByType.entries)
            if (newestFirst.length >= 2)
              _SampleBars(
                title: vitalLabel(kind),
                unit: unit,
                values: newestFirst.reversed.toList(),
              ),
          if (hasDashboard) ...[
            AskVitalsSummaryButton(patientId: widget.patientId),
            VitalsDashboard(
              patientId: widget.patientId,
              isElder: widget.isElder,
              summary: summary,
              items: items.whereType<Map<String, dynamic>>(),
            ),
          ],
          for (final raw in items)
            if (!hasDashboard && raw is Map<String, dynamic>)
              VitalReadingCard(reading: raw, patientId: widget.patientId),
          if (_history &&
              _data != null &&
              (_page > 1 || _data!['has_more'] == true))
            Wrap(spacing: 12, children: [
              TextButton(
                  onPressed: _busy || _page == 1
                      ? null
                      : () {
                          _page--;
                          _load();
                        },
                  child: const Text('Anterior')),
              Text('Página $_page'),
              TextButton(
                  onPressed: _busy || _data!['has_more'] != true
                      ? null
                      : () {
                          _page++;
                          _load();
                        },
                  child: const Text('Siguiente'))
            ])
        ]));
  }
}

class _SampleBars extends StatelessWidget {
  final String title;
  final String unit;
  final List<double> values;
  const _SampleBars(
      {required this.title, required this.unit, required this.values});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final low = values.reduce((a, b) => a < b ? a : b);
    final high = values.reduce((a, b) => a > b ? a : b);
    return Card(
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$title · $unit', style: theme.textTheme.titleMedium),
            const Text('Muestras de esta página, de izquierda a derecha.'),
            const SizedBox(height: 8),
            Semantics(
              label:
                  'Valores en orden de registro: ${values.map(vitalNumber).join(', ')} $unit',
              excludeSemantics: true,
              child: SizedBox(
                height: 64,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final value in values)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Tooltip(
                            message: '${vitalNumber(value)} $unit',
                            child: Container(
                              height: high == low
                                  ? 36
                                  : 8 + 56 * (value - low) / (high - low),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.onPrimaryContainer,
                                borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(6)),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
