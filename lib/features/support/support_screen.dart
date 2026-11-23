import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/core_providers.dart';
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

class _SupportScreenState extends ConsumerState<SupportScreen> {
  bool _hasReply(dynamic ticket) =>
      (ticket['reply'] as String?)?.trim().isNotEmpty ?? false;

  final _subject = TextEditingController();
  final _message = TextEditingController();
  final _form = GlobalKey<FormState>();
  late final String? _userId;
  late Future<List<dynamic>> _tickets;
  bool _busy = false;
  String _category = 'other';

  @override
  void initState() {
    super.initState();
    _userId = ref.read(sessionProvider).valueOrNull?.id;
    _tickets = _load();
  }

  Future<List<dynamic>> _load() async {
    final result =
        await ref.read(apiClientProvider).dio.get('/support/tickets');
    return result.data['items'] as List<dynamic>;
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

  @override
  void dispose() {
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
            TextFormField(
                controller: _subject,
                maxLength: 120,
                enabled: !_busy,
                decoration: const InputDecoration(labelText: 'Asunto'),
                validator: (value) =>
                    value!.trim().isEmpty ? 'Escribe un asunto.' : null),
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
                        if (ticket['resolved_at'] != null)
                          const Text('Resuelto')
                        else if (_hasReply(ticket))
                          const Text('Respondido')
                        else
                          const Text('Pendiente'),
                        if (_hasReply(ticket)) Text(ticket['reply'] as String),
                        if (ticket['rating'] != null)
                          Text('Tu calificación: ${ticket['rating']} de 5')
                        else if (ticket['can_rate'] as bool? ?? _hasReply(ticket))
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
