import '../../core/theme/action_feedback_layout.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:go_router/go_router.dart';
import '../../core/domain/enums.dart';
import '../../core/network/api_exception.dart';
import '../auth/presentation/providers/session_provider.dart';
import '../moderation/report_action.dart';
import 'market_controller.dart';

String reviewSummary(Map<String, dynamic> item) {
  final count = item['review_count'], average = item['rating_average'];
  if (count == 0) return 'Sin reseñas';
  if (count is! int || average is! num) return 'Calificación no disponible';
  return '${average.toStringAsFixed(2)} de 5 · $count ${count == 1 ? 'reseña' : 'reseñas'}';
}

class CaregiverReviewsScreen extends ConsumerStatefulWidget {
  const CaregiverReviewsScreen({super.key, required this.caregiverId});
  final String caregiverId;
  @override
  ConsumerState<CaregiverReviewsScreen> createState() => _ReviewsState();
}

class _ReviewsState extends ConsumerState<CaregiverReviewsScreen> {
  final _comment = TextEditingController();
  final _cancel = CancelToken();
  late final String? _owner;
  Map<String, dynamic>? _data, _pending;
  String? _error;
  int? _stars;
  int _page = 1;
  bool _busy = false, _started = false, _denied = false, _closing = false;
  bool _submitted = false, _summaryStale = false;
  bool get _dirty =>
      _stars != null || _comment.text.isNotEmpty || _pending != null;
  bool get _sameOwner => ref.read(sessionProvider).valueOrNull?.id == _owner;
  String get _path => '/caregivers/${widget.caregiverId}/reviews';
  @override
  void initState() {
    super.initState();
    _owner = ref.read(sessionProvider).valueOrNull?.id;
  }

  @override
  void dispose() {
    _cancel.cancel();
    _comment.dispose();
    super.dispose();
  }

  void _fail(Object e) {
    if (!mounted || !_sameOwner) return;
    setState(() {
      if (e is ApiException && [401, 403, 404].contains(e.statusCode)) {
        _denied = true;
        _data = null;
      }
      _error = e is ApiException
          ? e.message
          : 'No pudimos confirmar la operación. Conservamos tu texto y el listado; reintenta.';
    });
  }

  Future<void> _load({int? page}) async {
    if (_busy || _denied || !_sameOwner) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(marketRepositoryProvider)
          .read(_path, {'page': page ?? _page}, _cancel);
      if (mounted && _sameOwner) {
        setState(() {
          _data = result;
          _summaryStale = false;
          _submitted = _submitted || result['already_reviewed'] == true;
          _page = page ?? _page;
        });
      }
    } catch (e) {
      _fail(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    if (_busy ||
        _denied ||
        !_sameOwner ||
        (_pending == null && (_submitted || _data?['can_review'] != true))) {
      return;
    }
    if (_stars == null || _comment.text.trim().isEmpty) {
      setState(() =>
          _error = 'Selecciona entre 1 y 5 estrellas y escribe un comentario.');
      return;
    }
    _pending ??=
        Map.unmodifiable({'stars': _stars!, 'comment': _comment.text.trim()});
    setState(() {
      _busy = true;
      _error = null;
    });
    var saved = false;
    try {
      await ref
          .read(marketRepositoryProvider)
          .write('POST', _path, _pending!, _cancel);
      if (mounted && _sameOwner) {
        setState(() {
          _pending = null;
          _submitted = true;
          _summaryStale = true;
          _stars = null;
          _comment.clear();
        });
        saved = true;
      }
    } catch (e) {
      if (e is ApiException && [400, 422, 429].contains(e.statusCode)) {
        _pending = null;
      }
      _fail(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (saved && mounted) await _load(page: 1);
  }

  Future<void> _back() async {
    if (_closing) return;
    _closing = true;
    try {
      if (_dirty) {
        final yes = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
                    title: const Text('Hay una reseña sin confirmar'),
                    content: const Text(
                        'Un envío sin respuesta puede haberse guardado. Revisa el listado antes de escribir otra reseña.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Seguir aquí')),
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Salir y descartar borrador'))
                    ]));
        if (!mounted || yes != true) return;
      }
      if (!mounted) return;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      } else {
        GoRouter.maybeOf(context)?.go('/marketplace');
      }
    } finally {
      _closing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final user = session.valueOrNull;
    final permitted = !session.isLoading &&
        !session.hasError &&
        user != null &&
        user.id == _owner &&
        [RoleType.family, RoleType.caregiver].contains(user.profile);
    if (permitted && !_started) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_load());
      });
    }
    return PopScope(
        canPop: !_dirty &&
            (GoRouter.maybeOf(context)?.canPop() ??
                Navigator.of(context).canPop()),
        onPopInvokedWithResult: (popped, _) {
          if (!popped) unawaited(_back());
        },
        child: Scaffold(
            appBar: AppBar(
                title: const Text('Reseñas'),
                leading: IconButton(
                    tooltip: 'Volver a la vitrina',
                    onPressed: _back,
                    icon: const Icon(Icons.arrow_back))),
            body: !permitted
                ? const Center(
                    child: Text(
                        'Este apartado está disponible para Familiar y Cuidador.'))
                : ActionFeedbackLayout(
                    message: _error,
                    messageKey: const Key('reviews-error'),
                    detail: _submitted && !_denied && _pending == null
                        ? 'Ya registraste una reseña para esta cuidadora.'
                        : null,
                    body:
                        ListView(padding: const EdgeInsets.all(20), children: [
                      const Text(
                          'Opiniones de usuarios. No acreditan contratación ni verificación profesional.'),
                      if (_busy) const LinearProgressIndicator(),
                      OutlinedButton(
                          onPressed: _busy || _denied ? null : () => _load(),
                          child: const Text('Actualizar reseñas')),
                      if (_data != null) ...[
                        Text(
                            _summaryStale
                                ? 'Calificación pendiente de actualizar'
                                : reviewSummary(_data!),
                            style: Theme.of(context).textTheme.titleLarge),
                        if (_pending != null)
                          const Text(
                              'Hay un envío sin confirmar. El reintento conserva las mismas estrellas y comentario.'),
                        if (user.profile == RoleType.family &&
                            ((_data!['can_review'] == true && !_submitted) ||
                                _pending != null)) ...[
                          const Text(
                              'Reseña pública. No incluyas nombres de pacientes, diagnósticos ni datos de contacto.'),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<int>(
                              key: ValueKey('stars-$_stars'),
                              initialValue: _stars,
                              decoration:
                                  const InputDecoration(labelText: 'Estrellas'),
                              items: [
                                for (var n = 1; n <= 5; n++)
                                  DropdownMenuItem(
                                      value: n, child: Text('$n de 5'))
                              ],
                              onChanged: _busy || _pending != null
                                  ? null
                                  : (v) => setState(() => _stars = v)),
                          const SizedBox(height: 12),
                          TextField(
                              key: const Key('review-comment'),
                              controller: _comment,
                              maxLength: 500,
                              maxLines: 4,
                              enabled: !_busy && !_denied,
                              readOnly: _pending != null,
                              decoration: const InputDecoration(
                                  labelText: 'Comentario breve'),
                              onChanged: (_) => setState(() {})),
                          FilledButton(
                              onPressed: _busy || _denied ? null : _send,
                              child: Text(_pending == null
                                  ? 'Enviar reseña'
                                  : 'Reintentar la misma reseña')),
                        ] else if (user.profile == RoleType.family &&
                            _data!['already_reviewed'] != true &&
                            !_submitted)
                          const Text(
                              'Para reseñar necesitas contacto previo o compartir un círculo activo con esta cuidadora.'),
                        for (final raw in (_data!['items'] as List? ?? []))
                          Card(
                              child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text('${raw['stars']} de 5',
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium),
                                        Text('${raw['comment']}'),
                                        Text(raw['by_me'] == true
                                            ? 'Tu reseña'
                                            : 'Integrante de AgeCare'),
                                        Text(
                                            'Fecha: ${DateTime.tryParse('${raw['created_at']}')?.toLocal() ?? 'No disponible'}'),
                                        ReportAction(
                                            contentType: 'review',
                                            contentRef: raw['id'] as String),
                                      ]))),
                        if (!_busy &&
                            !_summaryStale &&
                            (_data!['items'] as List? ?? []).isEmpty)
                          const Text('No hay reseñas visibles en esta página.'),
                        Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              TextButton(
                                  onPressed: _busy || _page == 1
                                      ? null
                                      : () => _load(page: _page - 1),
                                  child: const Text('Anterior')),
                              Text('Página $_page'),
                              TextButton(
                                  onPressed: _busy || _data!['has_more'] != true
                                      ? null
                                      : () => _load(page: _page + 1),
                                  child: const Text('Siguiente')),
                            ])
                      ],
                    ]))));
  }
}
