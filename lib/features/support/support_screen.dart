import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/core_providers.dart';
import '../../core/utils/request_id.dart';
import '../auth/presentation/providers/session_provider.dart';

const _categories = {
  'account_access': 'Acceso a mi cuenta',
  'wearable_sync': 'Sincronización del reloj o pulsera',
  'alerts_push': 'Alertas y notificaciones',
  'billing_plans': 'Cobros y planes',
  'medications': 'Medicamentos',
  'other': 'Otro tema',
};

class SupportScreen extends ConsumerStatefulWidget {
  const SupportScreen({super.key});

  @override
  ConsumerState<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends ConsumerState<SupportScreen>
    with WidgetsBindingObserver {
  bool _hasReply(dynamic ticket) =>
      (ticket['reply'] as String?)?.trim().isNotEmpty ?? false;

  final _subject = TextEditingController();
  final _message = TextEditingController();
  final _form = GlobalKey<FormState>();
  final _subjectFocus = FocusNode();
  Timer? _refresh;
  int _polls = 0, _loadGeneration = 0;
  late final String? _userId;
  late Future<List<dynamic>> _tickets;
  bool _busy = false;
  String _category = 'other';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _userId = ref.read(sessionProvider).valueOrNull?.id;
    _tickets = _load();
  }

  Future<List<dynamic>> _load() async {
    _refresh?.cancel();
    final generation = ++_loadGeneration;
    final result =
        await ref.read(apiClientProvider).dio.get('/support/tickets');
    final items = result.data['items'] as List<dynamic>;
    final pending = items.any((ticket) =>
        (ticket['replies'] as List<dynamic>? ?? const [])
            .any((reply) => reply['delivery_state'] == 'pending'));
    if (mounted && generation == _loadGeneration && pending && _polls < 10) {
      _refresh = Timer(const Duration(seconds: 3), () {
        if (!mounted || ref.read(sessionProvider).valueOrNull?.id != _userId) {
          return;
        }
        _polls++;
        setState(() => _tickets = _load());
      });
    }
    return items;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        mounted &&
        ref.read(sessionProvider).valueOrNull?.id == _userId) {
      _polls = 0;
      setState(() => _tickets = _load());
    } else if (state != AppLifecycleState.resumed) {
      _refresh?.cancel();
    }
  }

  Future<void> _newTicket() async {
    final form = _form.currentContext;
    if (form == null) return;
    await Scrollable.ensureVisible(form,
        duration: const Duration(milliseconds: 200));
    if (mounted) _subjectFocus.requestFocus();
  }

  Future<void> _change(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) {
        setState(() {
          _tickets = _load();
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text(
                  'No pudimos confirmar la operación. Actualiza tus tickets antes de repetirla.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _answer(String ticket) async {
    final sent = await showDialog<Object>(
        context: context,
        builder: (_) => _ReplyDialog(ticket: ticket, account: _userId));
    if ((sent == true || sent == 'new') && mounted) {
      _polls = 0;
      setState(() {
        _tickets = _load();
      });
      if (sent == 'new') await _newTicket();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refresh?.cancel();
    _subjectFocus.dispose();
    _subject.dispose();
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(sessionProvider).valueOrNull?.id != _userId) {
      return const SizedBox.shrink();
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Soporte')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Form(
          key: _form,
          child: Column(children: [
            const Text(
                'Describe el problema sin incluir datos médicos ni contraseñas.'),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
                initialValue: _category,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Categoría'),
                items: [
                  for (final option in _categories.entries)
                    DropdownMenuItem(
                        value: option.key, child: Text(option.value)),
                ],
                onChanged:
                    _busy ? null : (v) => setState(() => _category = v!)),
            const SizedBox(height: 12),
            TextFormField(
                focusNode: _subjectFocus,
                controller: _subject,
                maxLength: 120,
                enabled: !_busy,
                decoration: const InputDecoration(labelText: 'Asunto'),
                validator: (value) =>
                    value!.trim().isEmpty ? 'Escribe un asunto.' : null),
            const SizedBox(height: 12),
            TextFormField(
                controller: _message,
                maxLength: 2000,
                maxLines: 4,
                enabled: !_busy,
                decoration: const InputDecoration(labelText: 'Mensaje'),
                validator: (value) =>
                    value!.trim().isEmpty ? 'Escribe un mensaje.' : null),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () {
                      if (!_form.currentState!.validate()) return;
                      _change(() async {
                        await ref
                            .read(apiClientProvider)
                            .dio
                            .post('/support/tickets', data: {
                          'category': _category,
                          'subject': _subject.text.trim(),
                          'message': _message.text.trim(),
                        });
                        if (mounted) {
                          _subject.clear();
                          _message.clear();
                        }
                      });
                    },
              child: const Text('Enviar ticket'),
            ),
          ]),
        ),
        TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                      _polls = 0;
                      _tickets = _load();
                    }),
            child: const Text('Actualizar mis tickets')),
        FutureBuilder<List<dynamic>>(
          future: _tickets,
          builder: (_, snapshot) {
            if (snapshot.hasError) {
              return const Text('No pudimos cargar tus tickets.');
            }
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            if (snapshot.data!.isEmpty) {
              return const Text('Todavía no tienes tickets.');
            }
            return Column(children: [
              for (final ticket in snapshot.data!)
                Card(
                    child: ListTile(
                  title: Text(ticket['subject'] as String),
                  subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_categories[ticket['category']] ?? 'Otro tema'),
                        Text(ticket['message'] as String),
                        if (ticket['ticket_number'] != null)
                          Text('Ticket #${ticket['ticket_number']}'),
                        if (ticket['closed'] == true)
                          const Text('Ticket cerrado')
                        else if (ticket['resolved_at'] != null)
                          const Text('Resuelto')
                        else if (_hasReply(ticket))
                          const Text('Respondido')
                        else
                          const Text('Pendiente'),
                        if (_hasReply(ticket)) Text(ticket['reply'] as String),
                        for (final own
                            in ticket['replies'] as List<dynamic>? ?? const [])
                          Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Tú: ${own['body']}'),
                                if (own['delivery_state'] == 'pending')
                                  const Text(
                                      'Respuesta guardada, pendiente de entrega. Puedes actualizar más tarde.'),
                                if (own['delivery_state'] == 'rejected')
                                  Text(own['delivery_error_code'] ==
                                          'TICKET_CLOSED'
                                      ? 'Esta respuesta no se entregó porque el ticket está cerrado. Puedes abrir un ticket nuevo.'
                                      : 'Esta respuesta se conservó, pero no pudo entregarse. Puedes abrir un ticket nuevo.'),
                              ]),
                        if (ticket['closed'] == true)
                          TextButton(
                              onPressed: _busy ? null : _newTicket,
                              child: const Text('Abrir un ticket nuevo'))
                        else
                          TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _answer(ticket['id'] as String),
                              child: const Text('Responder')),
                        if (ticket['rating'] != null)
                          Text('Tu calificación: ${ticket['rating']} de 5')
                        else if (ticket['can_rate'] as bool? ??
                            _hasReply(ticket))
                          DropdownButton<int>(
                            isExpanded: true,
                            hint: const Text('Calificar atención'),
                            items: [
                              for (var i = 1; i <= 5; i++)
                                DropdownMenuItem(
                                    value: i, child: Text('$i de 5'))
                            ],
                            onChanged: _busy
                                ? null
                                : (rating) {
                                    if (rating == null) return;
                                    _change(() async {
                                      final id = ticket['id'];
                                      await ref.read(apiClientProvider).dio.put(
                                          '/support/tickets/$id/rating',
                                          data: {'rating': rating});
                                    });
                                  },
                          ),
                      ]),
                )),
            ]);
          },
        ),
      ]),
    );
  }
}

class _ReplyDialog extends ConsumerStatefulWidget {
  const _ReplyDialog({required this.ticket, required this.account});
  final String ticket;
  final String? account;

  @override
  ConsumerState<_ReplyDialog> createState() => _ReplyDialogState();
}

class _ReplyDialogState extends ConsumerState<_ReplyDialog> {
  final _body = TextEditingController();
  // El mismo identificador en cada reintento: el servidor no duplica.
  final _replyId = newRequestId();
  bool _sending = false;
  String? _error;
  bool _closed = false;

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _body.text.trim();
    if (_sending ||
        ref.read(sessionProvider).valueOrNull?.id != widget.account) {
      return;
    }
    if (text.isEmpty) {
      setState(() => _error = 'Escribe tu respuesta.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref.read(apiClientProvider).dio.post(
          '/support/tickets/${widget.ticket}/replies',
          data: {'reply_id': _replyId, 'body': text});
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _sending = false;
          _closed = error is DioException &&
              error.response?.data is Map &&
              (error.response?.data['error'] as Map?)?['code'] ==
                  'TICKET_CLOSED';
          _error = _closed
              ? 'Este ticket está cerrado. Tu texto se conserva aquí; puedes abrir un ticket nuevo.'
              : 'No pudimos enviar la respuesta. Revisa tu conexión e inténtalo de nuevo.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(sessionProvider).valueOrNull?.id != widget.account) {
      return const SizedBox.shrink();
    }
    return AlertDialog(
      title: const Text('Responder ticket'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              key: const Key('ticket-reply'),
              controller: _body,
              enabled: !_sending,
              maxLength: 2000,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Tu respuesta')),
          if (_error != null) Semantics(liveRegion: true, child: Text(_error!)),
        ]),
      ),
      actions: [
        if (_closed)
          TextButton(
              onPressed: () => Navigator.pop(context, 'new'),
              child: const Text('Abrir un ticket nuevo')),
        TextButton(
            onPressed: _sending ? null : () => Navigator.pop(context),
            child: const Text('Cancelar')),
        FilledButton(
            onPressed: _sending || _closed ? null : _send,
            child: Text(_sending ? 'Enviando…' : 'Enviar respuesta')),
      ],
    );
  }
}
