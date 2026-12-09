import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/enums.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/providers/core_providers.dart';
import '../../../core/theme/action_feedback_layout.dart';
import '../../../core/theme/section_widgets.dart';
import '../../../core/utils/request_id.dart';
import '../../auth/presentation/providers/session_provider.dart';
import '../data/clinical_file_cache.dart';
import '../data/clinical_files_repository.dart';
import 'clinical_files_panel.dart';

import 'clinical_file_labels.dart';

class DocumentsScreen extends ConsumerStatefulWidget {
  const DocumentsScreen({super.key, required this.patient});
  final String patient;
  @override
  ConsumerState<DocumentsScreen> createState() => _DocumentsState();
}

class _DocumentsState extends ConsumerState<DocumentsScreen> {
  final _cancel = CancelToken();
  final _title = TextEditingController();
  var _rows = <Map<String, dynamic>>[];
  bool _busy = false, _editable = false, _hasMore = false, _modern = false;
  bool _creationUnconfirmed = false;
  int _page = 1;
  String? _owner, _message, _record, _recordRequest, _attachmentRequest;
  String? _date, _savedTitle;
  ChosenClinicalFile? _file;
  FileLease? _lease;

  ClinicalFileCache get _cache => ref.read(clinicalFileCacheProvider);
  ClinicalFilesRepository get _files =>
      ref.read(clinicalFilesRepositoryProvider);
  String get _path => '/patients/${widget.patient}/controls';
  bool get _sameOwner =>
      mounted &&
      _owner != null &&
      ref.read(sessionProvider).valueOrNull?.id == _owner;

  @override
  void initState() {
    super.initState();
    final user = ref.read(sessionProvider).valueOrNull;
    if (user != null && user.profile != RoleType.elder) {
      _owner = user.id;
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _cancel.cancel();
    _file = null;
    _title.dispose();
    super.dispose();
  }

  Future<void> _load([int? page]) async {
    if (_busy || !_sameOwner) return;
    setState(() => _busy = true);
    try {
      final target = page ?? _page;
      final response = await guardApiCall(() => ref
          .read(apiClientProvider)
          .dio
          .get<Map<String, dynamic>>(_path,
              queryParameters: {
                'journal': true,
                'documents': true,
                'page': target
              },
              cancelToken: _cancel));
      if (!_sameOwner) return;
      final data = response.data ?? {};
      setState(() {
        _rows = (data['items'] as List? ?? [])
            .whereType<Map<String, dynamic>>()
            .toList();
        _editable = data['can_edit'] == true &&
            ref.read(sessionProvider).valueOrNull?.profile !=
                RoleType.caregiver;
        _hasMore = data['has_more'] == true;
        _modern = data['document_request_id_supported'] == true;
        _page = target;
      });
    } catch (error) {
      _failure(error);
    } finally {
      if (_sameOwner) setState(() => _busy = false);
    }
  }

  void _failure(Object error) {
    if (!_sameOwner) return;
    setState(() {
      if (error is ApiException && [401, 403, 404].contains(error.statusCode)) {
        _rows = [];
        _editable = false;
        _file = null;
        unawaited(_cache.leaveCircle(widget.patient));
      }
      _message = error is ApiException
          ? error.message
          : error is FormatException
              ? error.message.toString()
              : 'No pudimos completar la operación. Revisa la conexión y reintenta.';
    });
  }

  Future<void> _selectFile({required bool photo}) async {
    if (_busy || !_editable || !_sameOwner || _file != null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await _cache.bindOwner(_owner!);
      if (!_sameOwner) return;
      final lease = _cache.lease(_owner!, widget.patient);
      final file = await _cache.pick(lease);
      if (!_sameOwner || !_cache.valid(lease) || file == null) return;
      final isDocument =
          RegExp(r'\.(pdf|docx)$', caseSensitive: false).hasMatch(file.name);
      if (isDocument == photo) {
        throw FormatException(photo
            ? 'Selecciona una imagen JPG, PNG o WebP.'
            : 'Selecciona un archivo PDF o DOCX.');
      }
      setState(() {
        _file = file;
        _lease = lease;
        _attachmentRequest = newRequestId();
        _recordRequest = newRequestId();
      });
    } catch (error) {
      _failure(error);
    } finally {
      if (_sameOwner) setState(() => _busy = false);
    }
  }

  void _clearDraft() {
    _file = null;
    _lease = null;
    _record = null;
    _recordRequest = null;
    _attachmentRequest = null;
    _date = null;
    _savedTitle = null;
    _creationUnconfirmed = false;
    _title.clear();
  }

  Future<void> _send() async {
    if (_busy || !_sameOwner || _file == null) return;
    if (_title.text.trim().isEmpty) {
      setState(() => _message = 'Ingresa un título para el documento.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    var sent = false;
    try {
      if (_lease == null || !_cache.valid(_lease!)) {
        throw const FormatException(
            'El acceso cambió. Selecciona nuevamente el archivo.');
      }
      if (_record == null) {
        _savedTitle ??= _title.text.trim();
        _date ??= DateTime.now().toIso8601String().split('T').first;
        // Older API versions ignore this query key. If their POST response is
        // lost, disable blind retry and let the user review the record list.
        _creationUnconfirmed = true;
        final response = await guardApiCall(() =>
            ref.read(apiClientProvider).dio.post<Map<String, dynamic>>(_path,
                data: {
                  'notes': _savedTitle,
                  'control_date': _date,
                  'kind': 'exam',
                },
                queryParameters: {'document_request_id': _recordRequest},
                cancelToken: _cancel));
        if (!_sameOwner) return;
        _record = response.data?['control_id'] as String?;
        if (_record == null) {
          throw const FormatException(
              'No pudimos identificar el registro. Actualiza Documentos antes de reintentar.');
        }
        _creationUnconfirmed = false;
      }
      // Refresh the same record's version, not a new record or a new upload ID.
      final record = _record!;
      final info = await _files.list(widget.patient, record, _cancel);
      if (!_sameOwner) return;
      if (!_cache.valid(_lease!)) {
        throw const FormatException(
            'El acceso cambió. Selecciona nuevamente el archivo.');
      }
      if (info['can_edit'] != true) {
        throw const FormatException(
            'Ya no tienes permiso para adjuntar en este registro.');
      }
      await _files.upload(widget.patient, record, _file!, _attachmentRequest!,
          info['version'] as int, _cancel);
      if (!_sameOwner) return;
      setState(() {
        _clearDraft();
        _message = 'Documento subido.';
      });
      sent = true;
    } catch (error) {
      _failure(error);
    } finally {
      if (_sameOwner) setState(() => _busy = false);
    }
    if (sent) await _load(1);
  }

  Future<bool> _leave() async {
    if (_file == null && !_busy) return true;
    final confirm = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
              title: const Text('Documento sin confirmar'),
              content: const Text(
                  'Si se creó el registro, quedará disponible en Documentos para revisar o adjuntar el archivo.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialog, false),
                    child: const Text('Seguir aquí')),
                TextButton(
                    onPressed: () => Navigator.pop(dialog, true),
                    child: const Text('Salir')),
              ],
            ));
    return confirm == true;
  }

  Future<void> _openRecord(Map<String, dynamic> row) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ClinicalFilesPanel(
            patient: widget.patient, record: row['control_id'] as String)));
    if (_sameOwner) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider).valueOrNull;
    final allowed =
        user != null && user.id == _owner && user.profile != RoleType.elder;
    if (!allowed) {
      return Scaffold(
          appBar: AppBar(title: const Text('Documentos')),
          body: const Center(
              child: Text('Tu rol no permite consultar estos documentos.')));
    }
    final local = MaterialLocalizations.of(context);
    return PopScope(
      canPop: _file == null && !_busy,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop && await _leave() && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Documentos')),
        body: SafeArea(
          child: ActionFeedbackLayout(
            message: _message,
            messageKey: const Key('documents-feedback'),
            body: ListView(padding: const EdgeInsets.all(16), children: [
              if (_busy) const LinearProgressIndicator(),
              if (_editable && _file == null)
                SectionSurface(
                    tone: SectionTone.health,
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(clinicalFormats),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                              key: const Key('documents-pick'),
                              onPressed: _busy
                                  ? null
                                  : () => _selectFile(photo: false),
                              icon: const Icon(Icons.upload_file),
                              label: const Text('Subir PDF o Word')),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                              key: const Key('documents-photo'),
                              onPressed:
                                  _busy ? null : () => _selectFile(photo: true),
                              icon: const Icon(Icons.add_a_photo_outlined),
                              label: const Text('Subir foto del documento')),
                        ])),
              if (_file != null) ...[
                const SizedBox(height: 16),
                SectionSurface(
                    tone: SectionTone.health,
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                              'Seleccionado: ${_file!.name} · ${clinicalSize(_file!.bytes.length)}'),
                          const SizedBox(height: 12),
                          TextField(
                              key: const Key('documents-title'),
                              controller: _title,
                              maxLength: 120,
                              readOnly: _savedTitle != null || _busy,
                              decoration:
                                  const InputDecoration(labelText: 'Título')),
                          const SizedBox(height: 12),
                          if (_creationUnconfirmed && !_modern)
                            const Text(
                                'No se confirmó la creación. Revisa los registros antes de iniciar otro envío.'),
                          FilledButton.icon(
                              key: const Key('documents-send'),
                              onPressed:
                                  _busy || (_creationUnconfirmed && !_modern)
                                      ? null
                                      : _send,
                              icon: const Icon(Icons.attach_file),
                              label: Text(_record != null
                                  ? 'Adjuntar al mismo registro'
                                  : 'Guardar documento')),
                          const SizedBox(height: 8),
                          TextButton(
                              onPressed:
                                  _busy ? null : () => setState(_clearDraft),
                              child: const Text('Descartar selección')),
                        ])),
              ],
              const SizedBox(height: 16),
              OutlinedButton.icon(
                  onPressed: _busy ? null : _load,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Actualizar documentos')),
              const SizedBox(height: 16),
              if (!_busy && _rows.isEmpty)
                const Text('No hay documentos cargados.'),
              for (final row in _rows)
                Card(
                    child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(row['notes']?.toString() ?? 'Registro',
                                style: Theme.of(context).textTheme.titleMedium),
                            if (DateTime.tryParse(
                                    row['control_date'].toString())
                                case final date?)
                              Text(local.formatCompactDate(date)),
                            for (final file
                                in (row['attachments'] as List? ?? [])
                                    .whereType<Map>())
                              ListTile(
                                leading: Icon(clinicalIcon(file['media_type'])),
                                title: Text(file['filename'].toString()),
                                subtitle: Text([
                                  clinicalSize(file['byte_size']),
                                  if (DateTime.tryParse(
                                          file['created_at'].toString())
                                      case final date?)
                                    local.formatCompactDate(date.toLocal()),
                                ].join(' · ')),
                              ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                                onPressed:
                                    _busy ? null : () => _openRecord(row),
                                icon: const Icon(Icons.folder_open_outlined),
                                label: const Text('Ver adjuntos del registro')),
                          ],
                        ))),
              if (_page > 1 || _hasMore)
                Wrap(spacing: 12, runSpacing: 8, children: [
                  if (_page > 1)
                    TextButton(
                        onPressed: _busy ? null : () => _load(_page - 1),
                        child: const Text('Anterior')),
                  if (_hasMore)
                    TextButton(
                        onPressed: _busy ? null : () => _load(_page + 1),
                        child: const Text('Siguiente')),
                ]),
            ]),
          ),
        ),
      ),
    );
  }
}
