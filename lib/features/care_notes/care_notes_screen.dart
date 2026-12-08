import '../../core/theme/action_feedback_layout.dart';
import 'dart:async';
import '../assistant/ask_about_button.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/domain/enums.dart';
import '../../core/providers/core_providers.dart';
import '../../core/utils/request_id.dart';
import '../auth/presentation/providers/session_provider.dart';
import '../patients/presentation/providers/patients_providers.dart';

class CareNotesScreen extends ConsumerStatefulWidget {
  const CareNotesScreen({super.key, required this.patientId});
  final String patientId;
  @override
  ConsumerState<CareNotesScreen> createState() => _CareNotesState();
}

class _CareNotesState extends ConsumerState<CareNotesScreen> {
  final _body = TextEditingController(), _type = TextEditingController();
  final _cancel = CancelToken();
  List<dynamic> _items = [];
  String _kind = 'handover', _clientId = newRequestId();
  String? _error;
  DateTime? _occurred;
  bool _started = false,
      _busy = false,
      _uncertain = false,
      _denied = false,
      _closing = false,
      _more = false;
  int _page = 1;
  late final String? _owner;
  bool get _dirty =>
      _body.text.isNotEmpty || _type.text.isNotEmpty || _uncertain;
  String get _path => '/patients/${widget.patientId}/care-notes';
  @override
  void initState() {
    super.initState();
    _owner = ref.read(sessionProvider).valueOrNull?.id;
  }

  @override
  void dispose() {
    _cancel.cancel();
    _body.dispose();
    _type.dispose();
    super.dispose();
  }

  Future<void> _load({int? page}) async {
    if (_busy || _denied) return;
    setState(() {
      _busy = true;
      if (!_uncertain) _error = null;
    });
    try {
      final r = await ref.read(apiClientProvider).dio.get<Map<String, dynamic>>(
          _path,
          queryParameters: {'page': page ?? _page},
          cancelToken: _cancel);
      if (mounted) {
        setState(() {
          _items = r.data!['items'] as List<dynamic>;
          _more = r.data!['has_more'] == true;
          _page = page ?? _page;
        });
      }
    } catch (e) {
      _fail(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _fail(Object e) {
    if (!mounted) return;
    final denied =
        e is DioException && [401, 403, 404].contains(e.response?.statusCode);
    setState(() {
      if (denied) {
        _denied = true;
        _items = [];
      }
      _error = denied
          ? 'El círculo o el permiso ya no están disponibles.'
          : 'No pudimos confirmar la operación. Conservamos el texto; revisa el listado y reintenta el mismo envío.';
    });
  }

  Future<void> _date() async {
    final now = DateTime.now();
    final day = await showDatePicker(
        context: context,
        initialDate: _occurred ?? now,
        firstDate: DateTime(2000),
        lastDate: now);
    if (!mounted || day == null) return;
    final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(_occurred ?? now));
    if (!mounted || time == null) return;
    setState(() => _occurred =
        DateTime(day.year, day.month, day.day, time.hour, time.minute));
  }

  Future<void> _send() async {
    if (_busy || _denied) return;
    if (_body.text.trim().isEmpty ||
        (_kind == 'incident' && _type.text.trim().isEmpty)) {
      setState(() =>
          _error = 'Escribe la nota y, si es un incidente, indica su tipo.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    var saved = false;
    try {
      await ref
          .read(apiClientProvider)
          .dio
          .post(_path, cancelToken: _cancel, data: {
        'client_id': _clientId,
        'kind': _kind,
        'body': _body.text.trim(),
        if (_kind == 'incident') 'incident_type': _type.text.trim(),
        if (_occurred != null)
          'occurred_at': _occurred!.toUtc().toIso8601String(),
      });
      if (mounted) {
        setState(() {
          _body.clear();
          _type.clear();
          _occurred = null;
          _clientId = newRequestId();
          _uncertain = false;
        });
      }
      saved = true;
    } catch (e) {
      if (mounted) {
        setState(() => _uncertain = !(e is DioException &&
            [400, 422, 429].contains(e.response?.statusCode)));
      }
      _fail(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && saved) await _load(page: 1);
  }

  Future<void> _back() async {
    if (_closing) return;
    _closing = true;
    try {
      if (_dirty) {
        final yes = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
                    title: const Text('Hay cambios sin guardar'),
                    content: const Text(
                        'Si el envío quedó sin confirmar, puede haberse guardado. Revisa el listado antes de crear otra nota.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Seguir aquí')),
                      TextButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Descartar borrador'))
                    ]));
        if (!mounted || yes != true) return;
      }
      if (!mounted) return;
      final router = GoRouter.maybeOf(context);
      if (router == null) {
        Navigator.of(context).pop();
      } else if (router.canPop()) {
        router.pop();
      } else {
        router.go('/patients/${widget.patientId}?section=health');
      }
    } finally {
      _closing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider),
        patient = ref.watch(patientDetailProvider(widget.patientId));
    final permitted = !session.isLoading &&
        !session.hasError &&
        session.valueOrNull?.id == _owner &&
        !patient.isLoading &&
        !patient.hasError &&
        patient.valueOrNull != null &&
        patient.valueOrNull!.role != RoleType.elder;
    if (permitted && !_started) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_load());
      });
    }
    return PopScope(
        canPop: !_dirty && (GoRouter.maybeOf(context)?.canPop() ?? true),
        onPopInvokedWithResult: (popped, _) {
          if (!popped) unawaited(_back());
        },
        child: Scaffold(
            appBar: AppBar(
                title: const Text('Incidentes y relevo'),
                leading: IconButton(
                    tooltip: 'Volver',
                    onPressed: _back,
                    icon: const Icon(Icons.arrow_back))),
            body: !permitted
                ? const Center(
                    child:
                        Text('Comprobando el acceso o permiso no disponible.'))
                : ActionFeedbackLayout(
                    message: _error,
                    body:
                        ListView(padding: const EdgeInsets.all(20), children: [
                      const Text(
                          'Registro compartido del círculo. No sustituye una atención de urgencia. Las notas guardadas conservan su autoría y no se sobrescriben.'),
                      if (_busy) const LinearProgressIndicator(),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                          key: const Key('care-note-kind'),
                          initialValue: _kind,
                          decoration: const InputDecoration(
                              labelText: 'Tipo de registro'),
                          items: const [
                            DropdownMenuItem(
                                value: 'incident', child: Text('Incidente')),
                            DropdownMenuItem(
                                value: 'handover',
                                child: Text('Nota de relevo'))
                          ],
                          onChanged: _busy || _uncertain || _denied
                              ? null
                              : (value) => setState(() => _kind = value!)),
                      if (_kind == 'incident') const SizedBox(height: 12),
                      if (_kind == 'incident')
                        TextField(
                            key: const Key('care-note-type'),
                            controller: _type,
                            enabled: !_busy && !_uncertain && !_denied,
                            maxLength: 60,
                            decoration: const InputDecoration(
                                labelText: 'Tipo de incidente'),
                            onChanged: (_) => setState(() {})),
                      const SizedBox(height: 12),
                      TextField(
                          key: const Key('care-note-body'),
                          controller: _body,
                          enabled: !_busy && !_uncertain && !_denied,
                          maxLength: 1200,
                          maxLines: 4,
                          decoration:
                              const InputDecoration(labelText: 'Nota breve'),
                          onChanged: (_) => setState(() {})),
                      Text(_occurred == null
                          ? 'Fecha y hora: al guardar'
                          : 'Fecha y hora: $_occurred'),
                      TextButton(
                          onPressed:
                              _busy || _uncertain || _denied ? null : _date,
                          child: const Text('Elegir fecha y hora')),
                      FilledButton(
                          onPressed: _busy || _denied ? null : _send,
                          child: Text(_uncertain
                              ? 'Reintentar el mismo envío'
                              : 'Guardar nota')),
                      OutlinedButton(
                          onPressed: _busy || _denied ? null : () => _load(),
                          child: const Text('Actualizar registros')),
                      for (final row in _items)
                        Card(
                            child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                          row['kind'] == 'incident'
                                              ? 'Incidente: ${row['incident_type']}'
                                              : 'Nota de relevo',
                                          style: const TextStyle(fontSize: 22)),
                                      Text('${row['body']}'),
                                      Text('Autor: ${row['author']}'),
                                      Text(
                                          'Fecha: ${DateTime.tryParse('${row['occurred_at']}')?.toLocal() ?? row['occurred_at']}'),
                                      AskAboutButton(
                                          patientId: widget.patientId,
                                          kind: 'observation',
                                          id: row['id'],
                                          label: row['kind'] == 'incident'
                                              ? 'incidente'
                                              : 'nota de relevo'),
                                    ]))),
                      if (!_busy && _items.isEmpty)
                        const Text('No hay registros todavía.'),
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
                                child: const Text('Siguiente'))
                          ]),
                    ]))));
  }
}
