import '../../core/diagnostics/usage_events.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/providers/core_providers.dart';

abstract interface class PhotoRepository {
  Future<Map<String, dynamic>> list(String patient, CancelToken cancel);
  Future<Uint8List> image(String patient, String id, CancelToken cancel);
  Future<void> upload(
      String patient, String caption, Uint8List bytes, CancelToken cancel);
  Future<void> membership(String patient, CancelToken cancel);
}

class ApiPhotoRepository implements PhotoRepository {
  final ApiClient api;
  ApiPhotoRepository(this.api);
  @override
  Future<Map<String, dynamic>> list(String p, CancelToken c) =>
      guardApiCall(() async => (await api.dio
              .get<Map<String, dynamic>>('/patients/$p/photos', cancelToken: c))
          .data!);
  @override
  Future<Uint8List> image(String p, String id, CancelToken c) =>
      guardApiCall(() async {
        final j = (await api.dio.get<Map<String, dynamic>>(
                '/patients/$p/photos/$id',
                cancelToken: c))
            .data!;
        if (j['media_type'] != 'image/jpeg' ||
            (j['image_base64'] as String).length > 710000) {
          throw const FormatException('Foto no válida');
        }
        return base64Decode(j['image_base64'] as String);
      });
  @override
  Future<void> upload(
          String p, String caption, Uint8List bytes, CancelToken c) =>
      guardApiCall(() async {
        await api.dio.post('/patients/$p/photos',
            data: {
              'caption': caption.trim(),
              'image_base64': base64Encode(bytes)
            },
            cancelToken: c);
      });
  @override
  Future<void> membership(String p, CancelToken c) => guardApiCall(() async {
        await api.dio.get('/patients/$p', cancelToken: c);
      });
}

final photoRepositoryProvider = Provider<PhotoRepository>(
    (ref) => ApiPhotoRepository(ref.watch(apiClientProvider)));
// Inyectable para QA: nunca abre archivos personales durante pruebas automáticas.
final photoPickerProvider =
    Provider<Future<Uint8List?> Function()>((ref) => () async {
          final picker = ImagePicker();
          final image = await picker.pickImage(
              source: ImageSource.gallery,
              maxWidth: 1200,
              maxHeight: 1200,
              imageQuality: 78,
              requestFullMetadata: false);
          if (image == null) return null;
          if (await image.length() > 2 * 1024 * 1024) {
            throw const FormatException('Selecciona una foto de hasta 2 MB.');
          }
          return image.readAsBytes();
        });

class PhotosPanel extends ConsumerStatefulWidget {
  final String patientId;
  final VoidCallback onAccessLost;
  final ValueChanged<bool> onDraftChanged;
  const PhotosPanel(
      {super.key,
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
  late final PhotoRepository _repo;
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
      _canUpload = false;
      _evict(_preview);
      _preview = null;
      _items = [];
    });
    try {
      final j = await _repo.list(widget.patientId, _cancel);
      if (!mounted || ticket != _epoch) return;
      _items = (j['items'] as List).cast<Map<String, dynamic>>();
      _canUpload = j['can_upload'] == true;
      _index = _index.clamp(0, _items.isEmpty ? 0 : _items.length - 1);
      if (_items.isNotEmpty) {
        final bytes = await _repo.image(
            widget.patientId, _items[_index]['photo_id'] as String, _cancel);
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
      final bytes = await ref.read(photoPickerProvider)();
      if (!mounted || ticket != _epoch) return;
      if (bytes != null) {
        _evict(_selected);
        _selected = bytes;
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
    if (!mounted || consent != true) return;
    setState(() => _upload = true);
    try {
      await _repo.upload(widget.patientId, caption, _selected!, _cancel);
      if (!mounted) return;
      _evict(_selected);
      _selected = null;
      _caption.clear();
      _message = 'Foto compartida.';
      widget.onDraftChanged(false);
    } catch (e) {
      if (!mounted) return;
      _uncertain =
          !(e is ApiException && [400, 413, 422, 429].contains(e.statusCode));
      await _error(e, write: true);
    } finally {
      if (mounted) setState(() => _upload = false);
    }
    if (mounted && !_denied) await _load();
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Expanded(
            child: ListView(padding: const EdgeInsets.all(20), children: [
          Row(children: [
            Expanded(
                child: Text('Fotos del círculo',
                    style: Theme.of(context).textTheme.headlineSmall)),
            IconButton(
                key: const Key('photos-refresh'),
                tooltip: 'Actualizar fotos',
                onPressed: _busy || _upload ? null : _load,
                icon: const Icon(Icons.refresh))
          ]),
          const Text('Momentos compartidos por tu círculo.'),
          const SizedBox(height: 12),
          if (_busy || _upload) const LinearProgressIndicator(),
          if (_message != null)
            Text(_message!, key: const Key('photos-feedback')),
          if (_canUpload) ...[
            const Divider(),
            OutlinedButton.icon(
                key: const Key('photos-pick'),
                onPressed: _busy || _upload ? null : _pick,
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Seleccionar foto')),
            if (_selected != null) ...[
              Image.memory(_selected!,
                  height: 180,
                  fit: BoxFit.contain,
                  errorBuilder: (_, e, st) => const Text(
                      'No se puede previsualizar esta imagen. Selecciona otra.')),
              TextField(
                  key: const Key('photo-caption'),
                  controller: _caption,
                  maxLength: 200,
                  readOnly: _upload || _uncertain,
                  decoration: const InputDecoration(
                      labelText: 'Descripción de la foto'),
                  onChanged: (_) => widget.onDraftChanged(true)),
              TextButton(
                  onPressed: _busy || _upload
                      ? null
                      : () {
                          setState(() {
                            _evict(_selected);
                            _selected = null;
                            _caption.clear();
                            _uncertain = false;
                          });
                          widget.onDraftChanged(false);
                        },
                  child: const Text('Descartar selección'))
            ]
          ],
          if (!_busy && _items.isEmpty)
            const Text('No hay fotos disponibles.', key: Key('photos-empty')),
          if (_preview != null) ...[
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
                    trailing: IconButton(
                      key: const Key('gallery-zoom'),
                      tooltip: _expandedPhoto ? 'Reducir foto' : 'Ampliar foto',
                      icon: Icon(_expandedPhoto
                          ? Icons.close_fullscreen
                          : Icons.open_in_full),
                      onPressed: () => setState(
                        () => _expandedPhoto = !_expandedPhoto,
                      ),
                    ),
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
        ])),
        if (_canUpload && _selected != null)
          SafeArea(
              top: false,
              child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                          key: const Key('photos-share'),
                          onPressed:
                              _busy || _upload || _uncertain ? null : _share,
                          child: const Text('Compartir foto')))))
      ]);

  Widget _galleryImage() => Image.memory(
        _preview!,
        key: const Key('circle-photo'),
        fit: BoxFit.contain,
        semanticLabel: _items[_index]['caption'] as String,
        errorBuilder: (_, __, ___) =>
            const Center(child: Text('Foto no disponible')),
      );
}
