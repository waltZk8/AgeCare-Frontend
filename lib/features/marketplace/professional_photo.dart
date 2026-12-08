import '../../core/theme/section_widgets.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/photo_mime.dart';
import '../../core/domain/enums.dart';
import '../auth/presentation/providers/session_provider.dart';
import '../photos/photos_panel.dart';
import '../photos/photo_recovery.dart';
import 'market_controller.dart';

String professionalInitials(String name) {
  final parts =
      name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
  return parts.isEmpty
      ? '?'
      : parts.take(2).map((s) => s.characters.first.toUpperCase()).join();
}

Uint8List assetBytes(Map<String, dynamic> data) {
  final encoded = data['content_base64'];
  if (data['media_type'] != 'image/jpeg' ||
      encoded is! String ||
      encoded.isEmpty ||
      encoded.length > 2800000) {
    throw const FormatException('Foto no válida');
  }
  return base64Decode(encoded);
}

void _forgetPhoto(Uint8List? bytes) {
  if (bytes != null) {
    unawaited(MemoryImage(bytes).evict());
  }
}

Widget photoCircle(Uint8List? bytes, String name, {double radius = 36}) =>
    CircleAvatar(
      radius: radius,
      child: bytes == null
          ? Text(professionalInitials(name))
          : ClipOval(
              child: _AvatarPixels(
                  bytes: bytes, name: name, diameter: radius * 2)),
    );

class _AvatarPixels extends StatefulWidget {
  const _AvatarPixels(
      {required this.bytes, required this.name, required this.diameter});
  final Uint8List bytes;
  final String name;
  final double diameter;

  @override
  State<_AvatarPixels> createState() => _AvatarPixelsState();
}

class _AvatarPixelsState extends State<_AvatarPixels> {
  ImageProvider<Object>? _image;

  @override
  void dispose() {
    unawaited(_image?.evict());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final next = ResizeImage.resizeIfNeeded(
      sectionImageWidth(context, widget.diameter),
      null,
      MemoryImage(widget.bytes),
    );
    if (_image != next) {
      unawaited(_image?.evict());
      _image = next;
    }
    return Image(
        image: next,
        width: widget.diameter,
        height: widget.diameter,
        fit: BoxFit.cover,
        semanticLabel: 'Foto de ${widget.name}',
        errorBuilder: (_, __, ___) =>
            Center(child: Text(professionalInitials(widget.name))));
  }
}

final professionalCameraProvider = Provider<Future<Uint8List?> Function()>(
    (_) => () => privatePhotoCapture(() async {
          final file = await ImagePicker().pickImage(
              source: ImageSource.camera,
              maxWidth: 1200,
              maxHeight: 1200,
              imageQuality: 78,
              requestFullMetadata: false);
          return file == null ? null : await readPickedPhoto(file);
        }));

class ProfessionalAvatar extends StatefulWidget {
  const ProfessionalAvatar(
      {super.key,
      required this.repository,
      required this.path,
      required this.name,
      this.load = true,
      this.editable = false,
      this.onEditing,
      this.radius = 36});
  final MarketRepository repository;
  final String path, name;
  final bool load, editable;
  final double radius;
  final ValueChanged<bool>? onEditing;
  @override
  State<ProfessionalAvatar> createState() => _AvatarState();
}

class _AvatarState extends State<ProfessionalAvatar> {
  final _cancel = CancelToken();
  Uint8List? _bytes;
  String? _error;
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    if (widget.load) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final data = await widget.repository.read(widget.path, {}, _cancel);
      if (mounted) {
        final bytes = assetBytes(data);
        if (_bytes != null) {
          unawaited(MemoryImage(_bytes!).evict());
        }
        setState(() {
          _bytes = bytes;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          if (e is ApiException && [401, 403, 404].contains(e.statusCode)) {
            if (_bytes != null) {
              unawaited(MemoryImage(_bytes!).evict());
            }
            _bytes = null;
          }
          _error = e is ApiException && e.statusCode == 404
              ? null
              : 'Foto no disponible';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _edit() async {
    widget.onEditing?.call(true);
    try {
      await Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => ProfessionalPhotoEditor(
              repository: widget.repository,
              path: widget.path,
              name: widget.name)));
    } finally {
      if (mounted) {
        widget.onEditing?.call(false);
      }
    }
    if (mounted) {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _cancel.cancel();
    if (_bytes != null) {
      unawaited(MemoryImage(_bytes!).evict());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        photoCircle(_bytes, widget.name, radius: widget.radius),
        if (widget.editable) ...[
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) Text(_error!),
          const SizedBox(height: 12),
          OutlinedButton.icon(
              onPressed: _busy ? null : _edit,
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(_bytes == null
                  ? 'Añadir foto de perfil'
                  : 'Cambiar foto de perfil')),
        ],
      ]);
}

class ProfessionalPhotoEditor extends ConsumerStatefulWidget {
  const ProfessionalPhotoEditor(
      {super.key,
      required this.repository,
      required this.path,
      required this.name});
  final MarketRepository repository;
  final String path, name;
  @override
  ConsumerState<ProfessionalPhotoEditor> createState() => _PhotoEditorState();
}

class _PhotoEditorState extends ConsumerState<ProfessionalPhotoEditor> {
  final _cancel = CancelToken();
  Uint8List? _current, _selected;
  Map<String, dynamic>? _pending;
  String? _method, _feedback;
  bool _busy = false, _consent = false, _denied = false, _leaving = false;
  late final _owner = ref.read(sessionProvider).valueOrNull?.id;
  bool get _allowed {
    final u = ref.read(sessionProvider).valueOrNull;
    return u != null && u.id == _owner && u.profile == RoleType.caregiver;
  }

  bool get _live => mounted && _allowed;
  bool get _dirty => _selected != null || _pending != null;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _allowed) {
        unawaited(_load());
      }
    });
  }

  void _fail(Object e) {
    if (!_live) return;
    setState(() {
      if (e is ApiException && [401, 403].contains(e.statusCode)) {
        _denied = true;
        _forgetPhoto(_current);
        _current = null;
      }
      _feedback = e is ApiException
          ? e.message
          : e is FormatException
              ? e.message.toString()
              : 'No pudimos completar el cambio. Conservamos la selección; revisa permisos y reintenta.';
    });
  }

  Future<void> _load() async {
    if (_busy || _denied || !_allowed) return;
    setState(() => _busy = true);
    try {
      final data = await widget.repository.read(widget.path, {}, _cancel);
      if (_live) {
        final bytes = assetBytes(data);
        _forgetPhoto(_current);
        setState(() => _current = bytes);
      }
    } catch (e) {
      if (e is ApiException && e.statusCode == 404) {
        if (_live) {
          _forgetPhoto(_current);
          setState(() => _current = null);
        }
      } else {
        _fail(e);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _pick(bool camera) async {
    if (_busy || _pending != null || _denied || !_allowed) return;
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      final bytes = await (camera
          ? ref.read(professionalCameraProvider)()
          : ref.read(photoPickerProvider)());
      if (!_live || bytes == null) return;
      detectPhotoMime(bytes);
      setState(() {
        if (!identical(_selected, _current)) {
          _forgetPhoto(_selected);
        }
        _selected = bytes;
        _consent = false;
      });
    } catch (e) {
      _fail(e);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _write() async {
    if (_busy || _denied || !_allowed) return;
    if (_pending == null) {
      if (_selected == null || !_consent) return;
      _method = 'PUT';
      _pending = Map.unmodifiable({
        'media_type': detectPhotoMime(_selected!),
        'content_base64': base64Encode(_selected!),
        'share_with_families': true
      });
    }
    setState(() => _busy = true);
    try {
      try {
        await widget.repository
            .write(_method!, widget.path, _pending!, _cancel);
      } catch (e) {
        if (!(_method == 'DELETE' &&
            e is ApiException &&
            e.statusCode == 404)) {
          rethrow;
        }
      }
      if (!_live) return;
      setState(() {
        if (!identical(_current, _selected)) {
          _forgetPhoto(_current);
        }
        if (_method == 'DELETE') {
          _forgetPhoto(_selected);
        }
        _current = _method == 'DELETE' ? null : _selected;
        _selected = null;
        _pending = null;
        _feedback = _method == 'DELETE' ? 'Foto quitada.' : 'Foto guardada.';
        _consent = false;
      });
    } catch (e) {
      _fail(e);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _remove() async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('Quitar foto profesional'),
                content: const Text(
                    'Tu perfil conservará sus datos y las familias verán tus iniciales.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Cancelar')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Quitar foto'))
                ]));
    if (yes == true && _live) {
      _method = 'DELETE';
      _pending = const {};
      await _write();
    }
  }

  Future<bool> _discard() async =>
      await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: const Text('Descartar cambio de foto'),
                  content: const Text(
                      'Un cambio sin respuesta puede haberse guardado. Revisa la foto publicada antes de elegir otra.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Seguir aquí')),
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Descartar cambio'))
                  ])) ??
      false;
  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;
    try {
      if ((_dirty || _busy) && !await _discard()) return;
      if (mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      _leaving = false;
    }
  }

  @override
  void dispose() {
    _cancel.cancel();
    for (final b in [_current, _selected]) {
      if (b != null) {
        unawaited(MemoryImage(b).evict());
      }
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(sessionProvider);
    return PopScope(
        canPop: !_dirty && !_busy,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) {
            unawaited(_leave());
          }
        },
        child: Scaffold(
            appBar: AppBar(
                title: const Text('Foto profesional'),
                leading: IconButton(
                    onPressed: _leave,
                    icon: const Icon(Icons.arrow_back),
                    tooltip: 'Volver al perfil')),
            body: !_allowed || _denied
                ? const Center(
                    child: Text('La foto no está disponible para esta cuenta.'))
                : ListView(padding: const EdgeInsets.all(20), children: [
                    const Text(
                        'Esta foto se muestra a las familias que puedan ver tu perfil publicado. No acredita verificación profesional.'),
                    const SizedBox(height: 16),
                    Center(
                        child: photoCircle(_selected ?? _current, widget.name,
                            radius: 72)),
                    if (_selected != null)
                      const Text('Vista previa de la foto elegida'),
                    if (_busy) const LinearProgressIndicator(),
                    if (_feedback != null)
                      Semantics(liveRegion: true, child: Text(_feedback!)),
                    OutlinedButton.icon(
                        onPressed: _busy || _pending != null
                            ? null
                            : () => _pick(false),
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('Elegir de galería')),
                    if (_selected != null) ...[
                      CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _consent,
                          onChanged: _busy || _pending != null
                              ? null
                              : (v) => setState(() => _consent = v == true),
                          title: const Text(
                              'Autorizo mostrar esta foto a las familias que vean mi perfil.')),
                      if (_pending == null)
                        FilledButton(
                            onPressed: _busy || !_consent ? null : _write,
                            child: const Text('Guardar foto')),
                    ],
                    OutlinedButton.icon(
                        onPressed: _busy || _pending != null
                            ? null
                            : () => _pick(true),
                        icon: const Icon(Icons.camera_alt),
                        label: const Text('Tomar foto con cámara')),
                    if (_current != null)
                      TextButton(
                          onPressed: _busy || _pending != null ? null : _remove,
                          child: const Text('Quitar foto de perfil')),
                    if (_pending != null) ...[
                      FilledButton(
                          onPressed: _busy ? null : _write,
                          child: Text(_method == 'DELETE'
                              ? 'Reintentar quitar foto'
                              : 'Reintentar misma foto')),
                      TextButton(
                          onPressed: _busy
                              ? null
                              : () async {
                                  if (await _discard() && mounted) {
                                    setState(() {
                                      _selected = null;
                                      _pending = null;
                                      _consent = false;
                                    });
                                  }
                                },
                          child: const Text('Descartar cambio pendiente')),
                    ],
                    OutlinedButton(
                        onPressed: _busy ? null : _load,
                        child: const Text('Actualizar foto guardada')),
                  ])));
  }
}
