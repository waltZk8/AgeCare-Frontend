import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/core_providers.dart';

final photoHeartWriterProvider =
    Provider<Future<void> Function(String, String, bool, CancelToken)>(
        (ref) => (p, id, active, c) async {
              await ref.read(apiClientProvider).dio.put(
                  '/patients/$p/photos/$id/reaction',
                  data: {'active': active},
                  cancelToken: c);
            });

class PhotoHeart extends ConsumerStatefulWidget {
  const PhotoHeart(
      {super.key,
      required this.patient,
      required this.photo,
      required this.refresh});
  final String patient;
  final Map<String, dynamic> photo;
  final Future<void> Function() refresh;
  @override
  ConsumerState<PhotoHeart> createState() => _HeartState();
}

class _HeartState extends ConsumerState<PhotoHeart> {
  final _cancel = CancelToken();
  bool _busy = false;
  bool? _pending;
  bool? _confirmed;
  bool _stale = false;
  bool get _active => _confirmed ?? widget.photo['hearted_by_me'] == true;
  @override
  void didUpdateWidget(covariant PhotoHeart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.photo, widget.photo)) {
      _confirmed = null;
      _stale = false;
    }
  }

  String? _error;
  @override
  void dispose() {
    _cancel.cancel();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy) return;
    _pending ??= !_active;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(photoHeartWriterProvider)(widget.patient,
          widget.photo['photo_id'] as String, _pending!, _cancel);
      if (!mounted) return;
      _confirmed = _pending;
      _stale = true;
      _pending = null;
      await widget.refresh();
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'No pudimos confirmar el corazón. Reintenta la misma reacción.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        if (widget.photo['can_react'] == true)
          TextButton.icon(
              onPressed: _busy ? null : _send,
              icon: Icon(_active ? Icons.favorite : Icons.favorite_border),
              label: Text(_pending != null
                  ? 'Reintentar corazón'
                  : _active
                      ? 'Quitar corazón'
                      : 'Me gusta')),
        Text(_stale
            ? 'Corazón confirmado; cantidad pendiente de actualizar'
            : '${widget.photo['heart_count'] ?? 0} corazones'),
        if (_error != null) Text(_error!),
      ]);
}
