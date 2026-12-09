import '../../core/theme/action_feedback_layout.dart';
import '../../core/theme/labeled_field.dart';
import '../../core/theme/section_widgets.dart';
import '../moderation/report_action.dart';
import '../../core/router/section_back_scope.dart';
import '../../core/diagnostics/usage_events.dart';
import 'dart:async';
import 'photo_recovery.dart';
import 'photo_slideshow.dart';
import 'photo_heart.dart';
import '../auth/presentation/providers/session_provider.dart';
import '../../core/domain/enums.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/providers/core_providers.dart';
import '../controls/presentation/controls_panel.dart';

abstract interface class PhotoRepository {
  Future<Map<String, dynamic>> list(String patient, CancelToken cancel,
      {String category = 'general'});
  Future<Uint8List> image(String patient, String id, CancelToken cancel,
      {String category = 'general'});
  Future<void> delete(String patient, String id, CancelToken cancel);
  Future<void> upload(
      String patient, String caption, Uint8List bytes, CancelToken cancel,
      {ProgressCallback? progress,
      String category = 'general',
      String? controlId});
  Future<void> membership(String patient, CancelToken cancel);
}

class ApiPhotoRepository implements PhotoRepository {
  final ApiClient api;
  ApiPhotoRepository(this.api);
  @override
  Future<Map<String, dynamic>> list(String p, CancelToken c,
          {String category = 'general'}) =>
      guardApiCall(() async => (await api.dio.get<Map<String, dynamic>>(
              '/patients/$p/photos',
              queryParameters:
                  category == 'general' ? null : {'category': category},
              cancelToken: c))
          .data!);
  @override
  Future<Uint8List> image(String p, String id, CancelToken c,
          {String category = 'general'}) =>
      guardApiCall(() async {
        final j = (await api.dio.get<Map<String, dynamic>>(
                '/patients/$p/photos/$id',
                cancelToken: c))
            .data!;
        if ((category == 'clinical' && j['category'] != 'clinical') ||
            (category == 'general' &&
                j['category'] != null &&
                j['category'] != 'general') ||
            j['media_type'] != 'image/jpeg' ||
            (j['image_base64'] as String).length > 710000) {
          throw const FormatException('Foto no válida');
        }
        return base64Decode(j['image_base64'] as String);
      });
  @override
  Future<void> upload(String p, String caption, Uint8List bytes, CancelToken c,
          {ProgressCallback? progress,
          String category = 'general',
          String? controlId}) =>
      guardApiCall(() async {
        await api.dio.post('/patients/$p/photos',
            data: {
              'caption': caption.trim(),
              'image_base64': base64Encode(bytes),
              if (category != 'general') 'category': category,
              if (controlId != null) 'control_id': controlId,
            },
            options: Options(sendTimeout: const Duration(minutes: 2)),
            onSendProgress: progress,
            cancelToken: c);
      });
  @override
  Future<void> delete(String p, String id, CancelToken c) =>
      guardApiCall(() async {
        await api.dio.delete('/patients/$p/photos/$id', cancelToken: c);
      });
  @override
  Future<void> membership(String p, CancelToken c) => guardApiCall(() async {
        await api.dio.get('/patients/$p', cancelToken: c);
      });
}

final photoRepositoryProvider = Provider<PhotoRepository>(
    (ref) => ApiPhotoRepository(ref.watch(apiClientProvider)));
// Inyectable para QA: nunca abre archivos personales durante pruebas automáticas.
final photoPickerProvider = Provider<PhotoPickerAction>((_) => pickNativePhoto);

class PhotosPanel extends ConsumerStatefulWidget {
  final String category;
  final String patientId;
  final VoidCallback onAccessLost;
  final VoidCallback? onOpenDocuments;
  final ValueChanged<bool> onDraftChanged;
  const PhotosPanel(
      {super.key,
      this.onOpenDocuments,
      this.category = 'general',
      required this.patientId,
      required this.onAccessLost,
      required this.onDraftChanged});
  @override
  ConsumerState<PhotosPanel> createState() => _PhotosState();
}

class _PhotosState extends ConsumerState<PhotosPanel>
    with WidgetsBindingObserver {
  final _cancel = CancelToken(), _caption = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  Uint8List? _preview, _selected;
  int _index = 0, _epoch = 0;
  bool _confirming = false;
  bool _expandedPhoto = false;
  bool _busy = false,
      _upload = false,
      _canUpload = false,
      _uncertain = false,
      _denied = false;
  String? _message;
  double? _progress;
  bool _listed = false;
  late final PhotoRepository _repo;
  String? _controlId;
  bool get _clinical => widget.category == 'clinical';
  String get _pickerPanel => _clinical ? 'gallery:clinical' : 'gallery';
  String get _title => _clinical ? 'Fotografías clínicas' : 'Recuerdos';
  @override
  void initState() {
    super.initState();
    recordUsageOpen(ref, UsageFeature.photos);
    _repo = ref.read(photoRepositoryProvider);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  void _evict(Uint8List? bytes) {
    if (bytes != null) {
      unawaited(MemoryImage(bytes).evict());
    }
  }

  void _clear() {
    _evict(_preview);
    _evict(_selected);
    _preview = null;
    _selected = null;
    _controlId = null;
    _caption.clear();
    _items = [];
    widget.onDraftChanged(false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _epoch++;
    _cancel.cancel();
    _evict(_preview);
    _evict(_selected);
    _caption.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy && !_upload) {
      unawaited(_load());
    }
  }

  Future<void> _error(Object e, {bool write = false}) async {
    if (!mounted) return;
    if (e is ApiException && [401, 403, 404].contains(e.statusCode)) {
      _evict(_preview);
      _preview = null;
      _items = [];
      _expandedPhoto = false;
      _listed = false;
      _canUpload = false;
      try {
        await _repo.membership(widget.patientId, _cancel);
        if (!mounted) return;
        _message =
            'La foto o el permiso ya no están disponibles. Actualiza la galería.';
      } catch (check) {
        if (!mounted) return;
        if (check is ApiException &&
            [401, 403, 404].contains(check.statusCode)) {
          _denied = true;
          _clear();
          widget.onAccessLost();
        } else {
          _message = 'No pudimos comprobar el acceso. Reintenta con conexión.';
        }
      }
    } else {
      _message = write &&
              !(e is ApiException && e.statusCode >= 400 && e.statusCode < 500)
          ? 'No pudimos confirmar la carga. Puede haberse guardado. Revisa la galería antes de volver a compartirla.'
          : e is ApiException
              ? e.message
              : 'No pudimos abrir la foto. Usa JPEG, PNG o WebP de hasta 2 MB.';
    }
  }

  Future<void> _load() async {
    if (_busy || _upload || _denied) return;
    final ticket = ++_epoch;
    setState(() {
      _busy = true;
      _listed = false;
      _canUpload = false;
      _evict(_preview);
      _preview = null;
      _items = [];
    });
    try {
      final j = await _repo.list(widget.patientId, _cancel,
          category: widget.category);
      if (!mounted || ticket != _epoch) return;
      if (_clinical &&
          (j['photo_categories'] != true || j['category'] != 'clinical')) {
        _message =
            'Este servidor aún no ofrece fotografías clínicas. Los recuerdos siguen disponibles en Comunicación.';
        _listed = true;
        return;
      }
      _items = (j['items'] as List)
          .cast<Map<String, dynamic>>()
          .where((row) =>
              row['category'] == widget.category ||
              (!_clinical && row['category'] == null))
          .toList();
      _listed = true;
      final profile = ref.read(sessionProvider).valueOrNull?.profile;
      final roleCanUpload = profile == null ||
          profile == RoleType.family ||
          (_clinical && profile == RoleType.doctor);
      _canUpload = j['can_upload'] == true && roleCanUpload;
      if (!_canUpload && _selected != null) {
        _evict(_selected);
        _selected = null;
        _controlId = null;
        _caption.clear();
        widget.onDraftChanged(false);
      }
      _index = _index.clamp(0, _items.isEmpty ? 0 : _items.length - 1);
      if (_items.isNotEmpty) {
        final bytes = await _repo.image(
            widget.patientId, _items[_index]['photo_id'] as String, _cancel,
            category: widget.category);
        if (!mounted || ticket != _epoch) return;
        _preview = bytes;
      }
    } catch (e) {
      await _error(e);
    } finally {
      if (mounted && ticket == _epoch) setState(() => _busy = false);
    }
  }

  Future<void> _pick() async {
    if (_busy || _upload || !_canUpload) return;
    // El resultado queda ligado a esta instancia/círculo, nunca se recupera
    // automáticamente sobre otra cuenta tras una recreación de Android.
    final ticket = ++_epoch;
    setState(() => _busy = true);
    try {
      final bytes = await chooseCirclePhoto(
          ref, widget.patientId, _pickerPanel, ref.read(photoPickerProvider));
      if (!mounted || ticket != _epoch) return;
      if (bytes != null) {
        _evict(_selected);
        _selected = bytes;
        _controlId = null;
        _uncertain = false;
        _message = null;
        widget.onDraftChanged(true);
      }
    } catch (e) {
      if (mounted) {
        _message = e is FormatException
            ? e.message
            : 'No se pudo seleccionar la foto. Puedes intentarlo nuevamente.';
      }
    } finally {
      if (mounted && ticket == _epoch) setState(() => _busy = false);
    }
    // El selector pudo permanecer abierto mientras cambiaba la membresía.
    if (mounted && ticket == _epoch) await _load();
  }

  Future<void> _share() async {
    if (_confirming ||
        _busy ||
        _upload ||
        !_canUpload ||
        _uncertain ||
        _selected == null) {
      return;
    }
    final caption = _caption.text.trim();
    if (caption.isEmpty || caption.runes.length > 200) {
      setState(
          () => _message = 'Escribe una descripción de hasta 200 caracteres.');
      return;
    }
    _confirming = true;
    final consent = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Compartir con el círculo'),
                content: const Text(
                    'La foto y su descripción serán visibles para los integrantes autorizados. Comparte solo imágenes con consentimiento.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancelar')),
                  TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Compartir foto'))
                ]));
    _confirming = false;
    if (!mounted ||
        consent != true ||
        !_canUpload ||
        _selected == null ||
        _busy) {
      return;
    }
    setState(() {
      _upload = true;
      _progress = null;
      _message = null;
    });
    try {
      await _repo.upload(widget.patientId, caption, _selected!, _cancel,
          category: widget.category,
          controlId: _clinical ? _controlId : null, progress: (sent, total) {
        if (mounted && total > 0) setState(() => _progress = sent / total);
      });
      if (!mounted) return;
      _evict(_selected);
      _selected = null;
      _controlId = null;
      _caption.clear();
      _message = 'Foto compartida.';
      widget.onDraftChanged(false);
    } catch (e) {
      if (!mounted) return;
      _uncertain = !(e is ApiException &&
          e.statusCode >= 400 &&
          e.statusCode < 500 &&
          e.statusCode != 408);
      await _error(e, write: true);
    } finally {
      if (mounted) setState(() => _upload = false);
    }
    if (mounted && !_denied) await _load();
  }

  Future<void> _chooseControl() async {
    final id = await showDialog<String>(
        context: context,
        builder: (_) => _PhotoControlPicker(patient: widget.patientId));
    if (mounted && id != null) setState(() => _controlId = id);
  }

  Future<void> _deletePhoto() async {
    final id = _items[_index]['photo_id'] as String;
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Eliminar foto'),
              content: const Text(
                  'Se eliminará esta foto del círculo. El control vinculado se conserva.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancelar')),
                TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Eliminar'))
              ],
            ));
    if (!mounted || confirmed != true) return;
    setState(() => _busy = true);
    try {
      await _repo.delete(widget.patientId, id, _cancel);
      if (mounted) _message = 'Foto eliminada.';
    } catch (e) {
      if (mounted) {
        await _error(e);
        if (e is! ApiException || e.statusCode >= 500) {
          _message =
              'No pudimos confirmar la eliminación. Actualiza la galería antes de reintentar.';
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && !_denied) await _load();
  }

  @override
  Widget build(BuildContext context) => SectionBackHandler(
      enabled: _expandedPhoto,
      onBack: () async => setState(() => _expandedPhoto = false),
      child: ActionFeedbackLayout(
        message: _message,
        messageKey: const Key('photos-feedback'),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          Row(children: [
            Expanded(
                child: SectionHeading(
                    title: _title,
                    icon: Icons.photo_library_outlined,
                    tone: SectionTone.photos,
                    compact: true)),
            IconButton(
                key: const Key('photos-refresh'),
                tooltip: 'Actualizar fotos',
                onPressed: _busy || _upload ? null : _load,
                icon: const Icon(Icons.refresh))
          ]),
          if (_selected == null) ...[
            Text(_clinical
                ? 'Imágenes de cuidado compartidas con el círculo autorizado.'
                : 'Momentos compartidos por tu círculo.'),
            const SizedBox(height: 12),
          ],
          if (_selected == null &&
              !_clinical &&
              ref.watch(sessionProvider).valueOrNull?.profile == RoleType.elder)
            FilledButton.icon(
                onPressed: _busy || _denied
                    ? null
                    : () => Navigator.of(context).push(MaterialPageRoute<void>(
                        fullscreenDialog: true,
                        builder: (_) => PhotoSlideshow(
                            patient: widget.patientId,
                            items: List.of(_items),
                            repository: _repo))),
                icon: const Icon(Icons.slideshow),
                label: const Text('Presentación de recuerdos')),
          if (_busy || _upload)
            LinearProgressIndicator(
                value: _upload && _progress != 1 ? _progress : null),
          if (_upload)
            Text(_progress == 1 ? 'Esperando confirmación…' : 'Enviando foto…'),
          if (_listed && !_canUpload && !_busy && !_denied)
            Text(_clinical
                ? 'Puedes ver las fotografías clínicas. Familiares y médicos pueden subirlas.'
                : 'Puedes ver los recuerdos. Solo familiares pueden compartirlos aquí.'),
          if (_clinical &&
              widget.onOpenDocuments != null &&
              !_denied &&
              !_canUpload) ...[
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: _busy ? null : widget.onOpenDocuments,
              icon: const Icon(Icons.description_outlined),
              label: const Text('Para PDF o Word, abre Documentos'),
            ),
          ],
          if (_uncertain && !_upload && !_busy && _canUpload)
            TextButton(
                onPressed: () => setState(() => _uncertain = false),
                child: const Text('Revisé la galería. Habilitar reintento')),
          if (_canUpload && _selected == null) ...[
            Card(
                child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text('Agregar foto'),
                          const SizedBox(height: 12),
                          _pickButton(),
                        ]))),
            if (_clinical && widget.onOpenDocuments != null) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: _busy || _upload ? null : widget.onOpenDocuments,
                icon: const Icon(Icons.description_outlined),
                label: const Text('Para PDF o Word, abre Documentos'),
              ),
            ],
          ],
          if (_canUpload && _selected != null) ...[
            const SizedBox(height: 12),
            Card(
                child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text('Foto seleccionada'),
                          const SizedBox(height: 12),
                          Image.memory(_selected!,
                              height: 140,
                              fit: BoxFit.contain,
                              errorBuilder: (_, e, st) => const Text(
                                  'No se puede previsualizar esta imagen. Selecciona otra.')),
                          const SizedBox(height: 12),
                          LabeledField(
                              label: 'Descripción obligatoria',
                              child: TextField(
                                  key: const Key('photo-caption'),
                                  controller: _caption,
                                  maxLength: 200,
                                  readOnly: _upload || _uncertain,
                                  onChanged: (_) =>
                                      widget.onDraftChanged(true))),
                          if (_clinical)
                            OutlinedButton(
                              onPressed: _busy || _upload || _uncertain
                                  ? null
                                  : _chooseControl,
                              child: Text(_controlId == null
                                  ? 'Vincular a un control (opcional)'
                                  : 'Cambiar control vinculado'),
                            ),
                          if (_controlId != null)
                            TextButton(
                                onPressed: _upload
                                    ? null
                                    : () => setState(() => _controlId = null),
                                child: const Text('Quitar vínculo al control')),
                          TextButton(
                              onPressed: _busy || _upload
                                  ? null
                                  : () {
                                      setState(() {
                                        _evict(_selected);
                                        _selected = null;
                                        _controlId = null;
                                        _caption.clear();
                                        _uncertain = false;
                                        _message = null;
                                      });
                                      widget.onDraftChanged(false);
                                    },
                              child: const Text('Cancelar')),
                          const SizedBox(height: 8),
                          _pickButton(),
                        ]))),
          ],
          if (!_busy && _items.isEmpty && _selected == null)
            Text(
                _clinical
                    ? 'No hay fotografías clínicas disponibles.'
                    : 'No hay recuerdos disponibles.',
                key: const Key('photos-empty')),
          if (_preview != null) ...[
            const SizedBox(height: 16),
            Text(_clinical ? 'Fotografías subidas' : 'Recuerdos compartidos',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (context, limits) => SizedBox(
                      height: _expandedPhoto
                          ? (MediaQuery.sizeOf(context).height * .60)
                              .clamp(235.0, 640.0)
                          : (limits.maxWidth * .92).clamp(260.0, 440.0),
                      child: _expandedPhoto
                          ? InteractiveViewer(
                              key: ValueKey(_items[_index]['photo_id']),
                              maxScale: 4,
                              child: _galleryImage(),
                            )
                          : _galleryImage(),
                    ),
                  ),
                  ListTile(
                    title: Text(_items[_index]['caption'] as String),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      ReportAction(
                          key: ValueKey('report-${_items[_index]['photo_id']}'),
                          contentType: 'photo',
                          contentRef: _items[_index]['photo_id'] as String,
                          compact: true),
                      IconButton(
                        key: const Key('gallery-zoom'),
                        tooltip:
                            _expandedPhoto ? 'Reducir foto' : 'Ampliar foto',
                        icon: Icon(_expandedPhoto
                            ? Icons.close_fullscreen
                            : Icons.open_in_full),
                        onPressed: () => setState(
                          () => _expandedPhoto = !_expandedPhoto,
                        ),
                      ),
                    ]),
                  ),
                  if (!_clinical)
                    PhotoHeart(
                        key: ValueKey('heart-${_items[_index]['photo_id']}'),
                        patient: widget.patientId,
                        photo: _items[_index],
                        refresh: _load),
                  if (_items[_index]['control_id'] != null)
                    const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('Vinculada a un control de este círculo')),
                  if (_items[_index]['can_delete'] == true)
                    TextButton(
                      onPressed: _busy || _upload ? null : _deletePhoto,
                      child: const Text('Eliminar foto'),
                    ),
                ],
              ),
            ),
            Wrap(spacing: 12, children: [
              TextButton(
                  onPressed: _busy || _upload || _index == 0
                      ? null
                      : () {
                          _index--;
                          _load();
                        },
                  child: const Text('Foto anterior')),
              Text('${_index + 1} de ${_items.length}'),
              TextButton(
                  onPressed: _busy || _upload || _index >= _items.length - 1
                      ? null
                      : () {
                          _index++;
                          _load();
                        },
                  child: const Text('Foto siguiente'))
            ])
          ],
        ]),
        actions: _canUpload && _selected != null
            ? SafeArea(
                top: false,
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                    child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                            key: const Key('photos-share'),
                            onPressed:
                                _busy || _upload || _uncertain ? null : _share,
                            child: const Text('Enviar foto')))))
            : null,
      ));

  Widget _pickButton() => OutlinedButton.icon(
      key: const Key('photos-pick'),
      onPressed: _busy || _upload ? null : _pick,
      icon: const Icon(Icons.photo_library_outlined),
      label: Text(hasCircleRecovery(ref, widget.patientId, _pickerPanel)
          ? 'Recuperar foto seleccionada'
          : 'Seleccionar foto'));

  Widget _galleryImage() => Image.memory(
        _preview!,
        key: const Key('circle-photo'),
        fit: BoxFit.contain,
        semanticLabel: _items[_index]['caption'] as String,
        errorBuilder: (_, __, ___) =>
            const Center(child: Text('Foto no disponible')),
      );
}

class _PhotoControlPicker extends ConsumerStatefulWidget {
  const _PhotoControlPicker({required this.patient});
  final String patient;
  @override
  ConsumerState<_PhotoControlPicker> createState() =>
      _PhotoControlPickerState();
}

class _PhotoControlPickerState extends ConsumerState<_PhotoControlPicker> {
  CancelToken? _request;
  List<({String id, String label})> _items = [];
  int _page = 1;
  bool _busy = false, _more = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load(1);
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  Future<void> _load(int page) async {
    if (_busy) return;
    final token = _request = CancelToken();
    final timer = Timer(const Duration(seconds: 8), token.cancel);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(controlsRepositoryProvider)
          .load(widget.patient, page, token);
      if (!mounted) return;
      setState(() {
        _items = [
          for (final row in result.items)
            (id: row.id, label: '${row.date} · ${row.notes}')
        ];
        _page = page;
        _more = result.hasMore;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'No pudimos consultar los controles. Reintenta o continúa sin vínculo.');
      }
    } finally {
      timer.cancel();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Vincular a un control'),
        content: SizedBox(
            width: 480,
            height: 300,
            child: _busy
                ? const Center(child: CircularProgressIndicator())
                : ListView(children: [
                    if (_error != null) Text(_error!),
                    if (_error != null)
                      TextButton(
                          onPressed: () => _load(_page),
                          child: const Text('Reintentar')),
                    if (_items.isEmpty && _error == null)
                      const Text('No hay controles disponibles.'),
                    for (final item in _items)
                      ListTile(
                          title: Text(item.label,
                              maxLines: 3, overflow: TextOverflow.ellipsis),
                          onTap: () => Navigator.pop(context, item.id)),
                    Wrap(children: [
                      if (_page > 1)
                        TextButton(
                            onPressed: () => _load(_page - 1),
                            child: const Text('Anteriores')),
                      if (_more)
                        TextButton(
                            onPressed: () => _load(_page + 1),
                            child: const Text('Siguientes'))
                    ]),
                  ])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Volver a la foto'))
        ],
      );
}
