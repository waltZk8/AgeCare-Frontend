import 'dart:async';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../core/network/api_exception.dart';
import 'photos_panel.dart';

class PhotoSlideshow extends StatefulWidget {
  const PhotoSlideshow(
      {super.key,
      required this.patient,
      required this.items,
      required this.repository,
      this.interval = const Duration(seconds: 6)});
  final String patient;
  final List<Map<String, dynamic>> items;
  final PhotoRepository repository;
  final Duration interval;
  @override
  State<PhotoSlideshow> createState() => _SlideshowState();
}

class _SlideshowState extends State<PhotoSlideshow>
    with WidgetsBindingObserver {
  final _cancel = CancelToken();
  Timer? _timer;
  int _index = 0;
  int? _retryIndex;
  Uint8List? _image;
  bool _busy = false, _paused = false, _denied = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.items.isNotEmpty) unawaited(_load(0));
    _timer = Timer.periodic(widget.interval, (_) {
      if (!_paused && !_busy && !_denied && widget.items.isNotEmpty) {
        unawaited(_load((_index + 1) % widget.items.length));
      }
    });
  }

  Future<void> _load(int index) async {
    if (_busy || _denied) return;
    setState(() => _busy = true);
    try {
      final bytes = await widget.repository.image(
          widget.patient, widget.items[index]['photo_id'] as String, _cancel);
      if (mounted) {
        setState(() {
          _image = bytes;
          _index = index;
          _retryIndex = null;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _paused = true;
          _retryIndex = index;
          if (e is ApiException && [401, 403, 404].contains(e.statusCode)) {
            _image = null;
            _denied = true;
          }
          _error = _denied
              ? 'Este recuerdo ya no está disponible. Sal de la presentación para actualizar.'
              : 'No pudimos cargar el recuerdo. Conservamos la foto anterior; puedes reintentar.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && mounted) {
      setState(() => _paused = true);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _cancel.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (_image != null) unawaited(MemoryImage(_image!).evict());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
            automaticallyImplyLeading: false,
            title: const Text('Presentación de recuerdos')),
        body: SafeArea(
            child: Column(children: [
          Expanded(
              child: Center(
                  child: widget.items.isEmpty
                      ? const Text('No hay recuerdos disponibles.',
                          style: TextStyle(color: Colors.white))
                      : _image == null
                          ? Text(_busy ? 'Cargando recuerdo…' : 'Sin imagen',
                              style: const TextStyle(color: Colors.white))
                          : Image.memory(_image!,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => const Text(
                                  'No se puede mostrar la foto.',
                                  style: TextStyle(color: Colors.white))))),
          if (_image != null)
            Text(widget.items[_index]['caption'] as String? ?? '',
                style: const TextStyle(color: Colors.white)),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.white)),
          if (_busy) const LinearProgressIndicator(),
          if (widget.items.isNotEmpty && !_denied)
            Wrap(children: [
              TextButton(
                  onPressed:
                      _busy ? null : () => setState(() => _paused = !_paused),
                  child: Text(_paused
                      ? 'Continuar presentación'
                      : 'Pausar presentación')),
              TextButton(
                  onPressed: _busy
                      ? null
                      : () => _load(
                          _retryIndex ?? (_index + 1) % widget.items.length),
                  child: Text(_error != null
                      ? 'Reintentar recuerdo'
                      : 'Siguiente recuerdo')),
            ]),
          Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton.icon(
                  style:
                      FilledButton.styleFrom(minimumSize: const Size(240, 64)),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                  label: const Text('Salir de presentación'))),
        ])),
      );
}
