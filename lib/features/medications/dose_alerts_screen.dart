import 'dart:async';
import '../assistant/ask_about_button.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/domain/enums.dart';
import '../../core/providers/core_providers.dart';
import '../auth/presentation/providers/session_provider.dart';
import '../patients/presentation/providers/patients_providers.dart';
import 'vital_threshold_editor.dart';
import '../../core/utils/request_id.dart';

class DoseAlertsScreen extends ConsumerStatefulWidget {
  const DoseAlertsScreen({super.key, required this.patientId});
  final String patientId;
  @override
  ConsumerState<DoseAlertsScreen> createState() => _DoseAlertsState();
}

class _DoseAlertsState extends ConsumerState<DoseAlertsScreen> {
  final _cancel = CancelToken();
  List<dynamic> _items = [];
  bool _started = false, _busy = false, _more = false, _denied = false;
  int _page = 1;
  String? _error;
  bool _canSimulate = false;
  String? _fallClientId, _fallTime;
  late final String? _owner;
  String get _path => '/patients/${widget.patientId}/dose-alerts';
  @override
  void initState() {
    super.initState();
    _owner = ref.read(sessionProvider).valueOrNull?.id;
  }

  @override
  void dispose() {
    _cancel.cancel();
    super.dispose();
  }

  Future<void> _load({int? page}) async {
    if (_busy || _denied) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response = await ref
          .read(apiClientProvider)
          .dio
          .get<Map<String, dynamic>>(_path,
              queryParameters: {'page': page ?? _page}, cancelToken: _cancel);
      if (!mounted) return;
      setState(() {
        _page = page ?? _page;
        _items = response.data!['items'] as List<dynamic>;
        _more = response.data!['has_more'] == true;
        _canSimulate = response.data!['can_simulate_fall'] == true;
      });
    } catch (error) {
      _fail(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _fail(Object error) {
    if (!mounted) return;
    final denied = error is DioException &&
        [401, 403, 404].contains(error.response?.statusCode);
    setState(() {
      if (denied) {
        _items = [];
        _denied = true;
      }
      _error = denied
          ? 'El círculo o el permiso ya no están disponibles.'
          : 'No pudimos confirmar la operación. Actualiza las alertas antes de repetirla.';
    });
  }

  Future<void> _attend(Map<String, dynamic> row) async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: Text(row['kind'] == 'fall'
                    ? 'Voy a atender la simulación'
                    : 'Atender alerta'),
                content: Text(row['kind'] == null || row['kind'] == 'dose'
                    ? 'Registra que revisaste esta alerta. No confirma una administración ni modifica la toma.'
                    : 'Registra que revisaste esta alerta. No acredita una atención médica. Las caídas son simulaciones.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancelar')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Marcar como atendida'))
                ]));
    if (!mounted || yes != true || _busy) return;
    setState(() => _busy = true);
    var done = false;
    try {
      await ref
          .read(apiClientProvider)
          .dio
          .post('$_path/${row['id']}/attend', cancelToken: _cancel);
      done = true;
    } catch (error) {
      _fail(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && done) await _load();
  }

  void _back() {
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
    } else {
      router.go('/patients/${widget.patientId}?section=health');
    }
  }

  Future<void> _openHelp(String id) async {
    await context.push<void>('/help/respond/$id?circle=${widget.patientId}');
    if (mounted) await _load();
  }

  Future<void> _simulateFall() async {
    if (_busy || _denied) return;
    final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('Simular una caída'),
                content: const Text(
                    'Se enviará un pedido de ayuda de prueba al círculo. No hay un dispositivo real validado.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Cancelar')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Enviar simulación'))
                ]));
    if (!mounted || yes != true) return;
    _fallClientId ??= newRequestId();
    _fallTime ??= DateTime.now().toUtc().toIso8601String();
    setState(() => _busy = true);
    try {
      await ref.read(apiClientProvider).dio.post(
          '/patients/${widget.patientId}/fall-events',
          data: {
            'client_id': _fallClientId,
            'measured_at': _fallTime,
            'source': 'simulator'
          },
          cancelToken: _cancel);
      _fallClientId = null;
      _fallTime = null;
    } catch (e) {
      _fail(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && _fallClientId == null) await _load(page: 1);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final patient = ref.watch(patientDetailProvider(widget.patientId));
    final same = !session.isLoading &&
        !session.hasError &&
        session.valueOrNull?.id == _owner;
    final role = patient.valueOrNull?.role;
    final permitted = same &&
        !patient.hasError &&
        !patient.isLoading &&
        role != null &&
        role != RoleType.elder;
    if (permitted && !_started) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_load());
      });
    }
    return PopScope(
        canPop: GoRouter.maybeOf(context)?.canPop() ?? true,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _back();
        },
        child: Scaffold(
            appBar: AppBar(
                title: const Text('Alertas de cuidado'),
                leading: GoRouter.maybeOf(context) == null
                    ? null
                    : IconButton(
                        tooltip: 'Volver',
                        onPressed: _back,
                        icon: const Icon(Icons.arrow_back))),
            body: !permitted
                ? Center(
                    child: Text(patient.isLoading
                        ? 'Comprobando el acceso…'
                        : 'Tu rol no administra las alertas de este círculo.'))
                : ListView(padding: const EdgeInsets.all(20), children: [
                    if (role == RoleType.caregiver || role == RoleType.doctor)
                      OutlinedButton(
                          onPressed: () => showDialog<void>(
                              context: context,
                              builder: (_) => VitalThresholdEditor(
                                  dio: ref.read(apiClientProvider).dio,
                                  patientId: widget.patientId)),
                          child: const Text('Configurar umbrales de vitales')),
                    if (_canSimulate)
                      OutlinedButton(
                          onPressed: _busy || _denied ? null : _simulateFall,
                          child: Text(_fallClientId == null
                              ? 'Simular caída'
                              : 'Reintentar la misma simulación')),
                    const Text(
                        'Sin confirmación no significa que el medicamento no se haya administrado. Revisa el registro con la persona responsable.'),
                    if (_busy) const LinearProgressIndicator(),
                    if (_error != null)
                      Text(_error!, key: const Key('dose-alert-error')),
                    OutlinedButton(
                        onPressed: _busy || _denied ? null : () => _load(),
                        child: const Text('Actualizar alertas')),
                    if (!_busy && _items.isEmpty && _error == null)
                      const Text('No hay alertas registradas.'),
                    for (final raw in _items)
                      Builder(builder: (context) {
                        final row = Map<String, dynamic>.from(raw as Map);
                        final kind = row['kind'] ?? 'dose';
                        return Card(
                            child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                          kind == 'dose'
                                              ? 'Toma sin confirmación: ${row['name'] ?? ''}'
                                              : kind == 'fall'
                                                  ? 'Caída · SIMULACIÓN, sin dispositivo real validado'
                                                  : 'Signo vital fuera de rango · ${row['source'] == 'simulator' ? 'SIMULACIÓN' : 'entrada manual sin validación clínica'}',
                                          style: const TextStyle(fontSize: 22)),
                                      if (kind == 'dose')
                                        Text(
                                            'Horario: ${DateTime.tryParse('${row['scheduled_at']}')?.toLocal() ?? row['scheduled_at']}'),
                                      if (kind == 'dose')
                                        Text(
                                            'Estado actual de la toma: ${switch (row['dose_status']) {
                                          'taken' =>
                                            'Administración registrada',
                                          'omitted' => 'Omisión registrada',
                                          'cancelled' => 'Cancelada',
                                          _ => 'Sin confirmación'
                                        }}'),
                                      if (row['attended_at'] != null)
                                        const Text('Alerta atendida')
                                      else if (kind == 'fall' &&
                                          row['help_id'] != null)
                                        FilledButton(
                                            onPressed: _busy || _denied
                                                ? null
                                                : () => _openHelp(
                                                    row['help_id'] as String),
                                            child: const Text(
                                                'Voy a atender · simulación'))
                                      else
                                        FilledButton(
                                            onPressed: _busy || _denied
                                                ? null
                                                : () => _attend(row),
                                            child:
                                                const Text('Atender alerta')),
                                      if (kind == 'fall' &&
                                          row['attended_at'] == null)
                                        TextButton(
                                            onPressed: _busy || _denied
                                                ? null
                                                : () => _attend(row),
                                            child: const Text(
                                                'Registrar revisión de la alerta')),
                                      AskAboutButton(
                                          patientId: widget.patientId,
                                          kind: 'alert',
                                          id: row['id'],
                                          label: 'alerta'),
                                    ])));
                      }),
                    Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          TextButton(
                              onPressed: _busy || _page == 1 || _denied
                                  ? null
                                  : () => _load(page: _page - 1),
                              child: const Text('Anterior')),
                          Text('Página $_page'),
                          TextButton(
                              onPressed: _busy || !_more || _denied
                                  ? null
                                  : () => _load(page: _page + 1),
                              child: const Text('Siguiente')),
                        ]),
                  ])));
  }
}
