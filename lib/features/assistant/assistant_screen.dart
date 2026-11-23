import '../../core/diagnostics/usage_events.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/network/api_exception.dart';
import '../../core/providers/core_providers.dart';
import '../auth/presentation/providers/session_provider.dart';
import '../patients/presentation/providers/patients_providers.dart';

typedef AskAssistant = Future<Map<String, dynamic>> Function(
    String patient, String text, CancelToken cancel);
final askAssistantProvider = Provider<AskAssistant>((ref) =>
    (patient, text, cancel) => guardApiCall(() async => (await ref
            .read(apiClientProvider)
            .dio
            .post<Map<String, dynamic>>('/patients/$patient/assistant/messages',
                data: {'text': text}, cancelToken: cancel))
        .data!));

class AssistantScreen extends ConsumerStatefulWidget {
  final String patientId;
  final bool inSheet;
  const AssistantScreen(
      {super.key, required this.patientId, this.inSheet = false});
  @override
  ConsumerState<AssistantScreen> createState() => _AssistantState();
}

class _AssistantState extends ConsumerState<AssistantScreen>
    with WidgetsBindingObserver {
  final _question = TextEditingController(), _form = GlobalKey<FormState>();
  CancelToken? _cancel;
  int _epoch = 0;
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _response;
  @override
  void initState() {
    super.initState();
    recordUsageOpen(ref, UsageFeature.aiAssistant);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _epoch++;
    _cancel?.cancel();
    _question.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _epoch++;
      _cancel?.cancel();
      setState(() {
        _response = null;
        _error = null;
        _busy = false;
      });
      ref.invalidate(patientDetailProvider(widget.patientId));
    }
  }

  Future<void> _ask() async {
    if (_busy || !_form.currentState!.validate()) return;
    final patient = ref.read(patientDetailProvider(widget.patientId));
    if (patient.isLoading || patient.hasError || !patient.hasValue) return;
    setState(() {
      _busy = true;
      _error = null;
      _response = null;
    });
    FocusManager.instance.primaryFocus?.unfocus();
    final epoch = ++_epoch;
    final cancel = _cancel = CancelToken();
    try {
      final result = await ref.read(askAssistantProvider)(
          widget.patientId, _question.text.trim(), cancel);
      if (!mounted || epoch != _epoch) return;
      if (result['answer'] is! String ||
          (result['answer'] as String).trim().isEmpty) {
        throw const FormatException('Missing assistant answer');
      }
      _response = {
        'answer': result['answer'],
        'sources': result['sources'] is List
            ? (result['sources'] as List).whereType<String>().toList()
            : <String>[],
      };
    } catch (e) {
      if (!mounted || epoch != _epoch) return;
      _error = e is ApiException
          ? e.message
          : 'No pudimos consultar el asistente. Puedes reintentar con conexión.';
      if (e is ApiException && [401, 403, 404].contains(e.statusCode)) {
        _question.clear();
        ref.invalidate(patientDetailProvider(widget.patientId));
      }
    } finally {
      if (mounted && epoch == _epoch) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider.select((value) => value.valueOrNull?.id),
        (previous, next) {
      if (previous == next) return;
      _epoch++;
      _cancel?.cancel();
      _question.clear();
      setState(() {
        _response = null;
        _error = null;
        _busy = false;
      });
    });
    final patient = ref.watch(patientDetailProvider(widget.patientId));
    return Scaffold(
        appBar: AppBar(
          title: const Text('Asistente AgeCare'),
          leading: widget.inSheet ? const CloseButton() : null,
        ),
        body: patient.when(
            skipLoadingOnRefresh: false,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) => Center(
                child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Text(
                          'No pudimos comprobar el acceso a este círculo.'),
                      TextButton(
                          onPressed: () => ref.invalidate(
                              patientDetailProvider(widget.patientId)),
                          child: const Text('Comprobar acceso'))
                    ]))),
            data: (p) => Center(
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child:
                        ListView(padding: const EdgeInsets.all(20), children: [
                      Text(p.fullName,
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 12),
                      const Text(
                          'Consulta la información registrada de esta persona. El asistente puede equivocarse: comprueba los registros antes de actuar. No diagnostica ni prescribe.'),
                      const SizedBox(height: 16),
                      Form(
                          key: _form,
                          child: TextFormField(
                              key: const Key('assistant-question'),
                              controller: _question,
                              enabled: !_busy,
                              minLines: 2,
                              maxLines: 5,
                              maxLength: 2000,
                              decoration: const InputDecoration(
                                  labelText: '¿Qué quieres consultar?'),
                              validator: (v) => v == null || v.trim().isEmpty
                                  ? 'Escribe una pregunta.'
                                  : v.trim().length > 2000
                                      ? 'Usa hasta 2000 caracteres.'
                                      : null)),
                      const SizedBox(height: 12),
                      ElevatedButton(
                          key: const Key('assistant-send'),
                          onPressed: _busy ? null : _ask,
                          child: Text(_busy ? 'Consultando…' : 'Consultar')),
                      if (_error != null)
                        Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: Semantics(
                                liveRegion: true, child: Text(_error!))),
                      if (_response != null) ...[
                        const SizedBox(height: 20),
                        Card(
                            child: Padding(
                                padding: const EdgeInsets.all(20),
                                child: SelectableText(
                                    _response!['answer'] as String? ??
                                        'No se recibió una respuesta.'))),
                        const Text('Fuentes consultadas',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        for (final source
                            in (_response!['sources'] as List? ?? []))
                          Text('• $source'),
                      ],
                    ])))));
  }
}
