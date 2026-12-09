import '../../../core/domain/enums.dart';
import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/action_feedback_layout.dart';
import '../../../core/utils/request_id.dart';
import '../../auth/presentation/providers/session_provider.dart';
import '../data/clinical_file_cache.dart';
import 'clinical_file_labels.dart';
import '../data/clinical_files_repository.dart';

class ClinicalFilesPanel extends ConsumerStatefulWidget {
  const ClinicalFilesPanel(
      {super.key, required this.patient, required this.record});
  final String patient, record;
  @override
  ConsumerState<ClinicalFilesPanel> createState() => _ClinicalFilesState();
}

class _ClinicalFilesState extends ConsumerState<ClinicalFilesPanel> {
  final _cancel = CancelToken();
  List<Map<String, dynamic>> _items = [];
  int _version = 1;
  bool _loading = false, _acting = false, _canEdit = false, _closing = false;
  String? _message, _clientId;
  ChosenClinicalFile? _selected;
  FileLease? _selectedLease;
  ClinicalFilesRepository get _repo =>
      ref.read(clinicalFilesRepositoryProvider);
  ClinicalFileCache get _cache => ref.read(clinicalFileCacheProvider);
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _cancel.cancel();
    _selected = null;
    super.dispose();
  }

  Future<void> _error(Object error) async {
    if (!mounted) return;
    if (error is ApiException && [401, 403, 404].contains(error.statusCode)) {
      await _cache.leaveCircle(widget.patient);
      if (!mounted) return;
      _items = [];
      _canEdit = false;
    }
    if (mounted) {
      setState(() => _message = error is ApiException
          ? error.message
          : error is FormatException
              ? error.message.toString()
              : 'No pudimos completar la operación. Revisa la conexión y reintenta.');
    }
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final data = await _repo.list(widget.patient, widget.record, _cancel);
      if (!mounted) return;
      // Esperar la sesión: sin perfil cargado no se puede decidir quién adjunta.
      final user = await ref.read(sessionProvider.future);
      if (!mounted) return;
      setState(() {
        _items = (data['items'] as List).cast<Map<String, dynamic>>();
        _version = data['version'] as int;
        _canEdit = data['can_edit'] == true &&
            user != null &&
            user.profile != RoleType.caregiver;
      });
    } catch (e) {
      await _error(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<FileLease> _lease() async {
    final owner = ref.read(sessionProvider).valueOrNull?.id;
    if (owner == null) {
      throw StateError('Inicia sesión.');
    }
    await _cache.bindOwner(owner);
    if (!mounted || ref.read(sessionProvider).valueOrNull?.id != owner) {
      throw StateError('La sesión cambió.');
    }
    return _cache.lease(owner, widget.patient);
  }

  Future<void> _pick() async {
    setState(() {
      _acting = true;
      _message = null;
    });
    try {
      final lease = await _lease();
      final file = await _cache.pick(lease);
      if (mounted && _cache.valid(lease) && file != null) {
        setState(() {
          _selected = file;
          _selectedLease = lease;
          _clientId = newRequestId();
          _message = null;
        });
      }
    } catch (e) {
      await _error(e);
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _send() async {
    if (_selected == null || _acting || !_canEdit) return;
    setState(() {
      _acting = true;
      _message = null;
    });
    try {
      if (_selectedLease == null || !_cache.valid(_selectedLease!)) {
        throw StateError('El acceso cambió. Selecciona nuevamente el archivo.');
      }
      await _repo.upload(widget.patient, widget.record, _selected!, _clientId!,
          _version, _cancel);
      if (mounted) {
        setState(() {
          _selected = null;
          _selectedLease = null;
          _message = 'Archivo adjuntado.';
        });
      }
    } catch (e) {
      await _error(e);
    } finally {
      if (mounted) setState(() => _acting = false);
    }
    if (mounted) await _load();
  }

  Future<void> _open(Map<String, dynamic> row) async {
    final media = row['media_type'] as String;
    if (media != 'image/jpeg') {
      final yes = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                  title: const Text('Abrir documento'),
                  content: const Text(
                      'AgeCare no dispone de antivirus. Abre solo documentos de confianza. Se compartirán con una aplicación instalada en este teléfono.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Cancelar')),
                    TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Abrir documento'))
                  ]));
      if (!mounted || yes != true) return;
    }
    setState(() {
      _acting = true;
      _message = null;
    });
    try {
      final lease = await _lease();
      // Every open performs a new authenticated download, even if a cache file exists.
      final bytes = await _repo.download(widget.patient, widget.record,
          row['attachment_id'] as String, _cancel);
      if (!mounted) return;
      final result = await _cache.open(
          lease, row['attachment_id'] as String, media, bytes);
      if (mounted) {
        setState(() => _message = result.type == ResultType.done
            ? 'Documento enviado a la aplicación elegida.'
            : result.type == ResultType.noAppToOpen
                ? 'No hay una aplicación instalada que pueda abrir este archivo.'
                : 'No pudimos abrir el archivo con una aplicación instalada.');
      }
    } catch (e) {
      await _error(e);
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _delete(Map<String, dynamic> row) async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Eliminar adjunto'),
                content: const Text('Se eliminará este archivo del registro.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancelar')),
                  TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Eliminar'))
                ]));
    if (!mounted || yes != true) return;
    setState(() {
      _acting = true;
      _message = null;
    });
    try {
      await _repo.delete(widget.patient, widget.record,
          row['attachment_id'] as String, _version, _cancel);
      if (mounted) setState(() => _message = 'Archivo eliminado.');
    } catch (e) {
      await _error(e);
    } finally {
      if (mounted) setState(() => _acting = false);
    }
    if (mounted) await _load();
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    try {
      if (_selected != null) {
        final yes = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
                    title: const Text('Archivo sin confirmar'),
                    content: const Text(
                        'Se descartará la selección de este teléfono. Si hubo un envío sin respuesta, revisa los adjuntos antes de volver a seleccionarlo.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Seguir aquí')),
                      TextButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Descartar selección'))
                    ]));
        if (yes != true || !mounted) return;
      }
      if (mounted) Navigator.pop(context);
    } finally {
      _closing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(sessionProvider);
    return PopScope(
        canPop: _selected == null,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _close();
        },
        child: Scaffold(
            appBar: AppBar(
                title: const Text('Adjuntos del registro'),
                leading: IconButton(
                    tooltip: 'Volver',
                    onPressed: _close,
                    icon: const Icon(Icons.arrow_back))),
            body: SafeArea(
              child: ActionFeedbackLayout(
                message: _message,
                messageKey: const Key('files-feedback'),
                body: ListView(padding: const EdgeInsets.all(20), children: [
                  const Text(
                      'Hasta 5 archivos por registro, 5 MB por archivo. Se comparten con los integrantes autorizados del círculo.'),
                  if (_loading || _acting) const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Text(clinicalFormats),
                                const SizedBox(height: 12),
                                OutlinedButton.icon(
                                  onPressed: _loading || _acting ? null : _load,
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Actualizar adjuntos'),
                                ),
                                if (_canEdit) ...[
                                  const SizedBox(height: 12),
                                  OutlinedButton.icon(
                                    key: const Key('files-pick'),
                                    onPressed: _acting ||
                                            _loading ||
                                            _items.length >= 5
                                        ? null
                                        : _pick,
                                    icon:
                                        const Icon(Icons.upload_file_outlined),
                                    label: const Text('Seleccionar archivo'),
                                  ),
                                ],
                              ]))),
                  if (_selected != null) ...[
                    const SizedBox(height: 12),
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text('Seleccionado: ${_selected!.name}'),
                                  const SizedBox(height: 12),
                                  FilledButton.icon(
                                    key: const Key('files-upload'),
                                    onPressed: _acting || _loading || !_canEdit
                                        ? null
                                        : _send,
                                    icon: const Icon(Icons.attach_file),
                                    label: const Text('Adjuntar al registro'),
                                  ),
                                  const SizedBox(height: 8),
                                  TextButton(
                                    onPressed: _acting
                                        ? null
                                        : () => setState(() {
                                              _selected = null;
                                              _selectedLease = null;
                                            }),
                                    child: const Text('Descartar selección'),
                                  ),
                                ]))),
                  ],
                  const SizedBox(height: 16),
                  if (_items.isNotEmpty) const Text('Archivos subidos'),
                  if (!_loading && _items.isEmpty)
                    const Text('Este registro todavía no tiene adjuntos.'),
                  for (final row in _items)
                    Card(
                        child: Column(children: [
                      ListTile(
                          title: Text(row['filename'] as String),
                          leading: Icon(clinicalIcon(row['media_type'])),
                          subtitle: Text([
                            clinicalSize(row['byte_size']),
                            if (DateTime.tryParse(row['created_at'].toString())
                                case final date?)
                              MaterialLocalizations.of(context)
                                  .formatCompactDate(date.toLocal()),
                          ].join(' · ')),
                          trailing: IconButton(
                              tooltip: 'Abrir archivo',
                              onPressed: _acting ? null : () => _open(row),
                              icon: const Icon(Icons.open_in_new))),
                      if (_canEdit)
                        TextButton(
                            onPressed: _acting ? null : () => _delete(row),
                            child: const Text('Eliminar adjunto'))
                    ])),
                ]),
              ),
            )));
  }
}
