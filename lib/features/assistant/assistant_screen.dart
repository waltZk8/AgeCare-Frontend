import '../../core/diagnostics/usage_events.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/network/api_exception.dart';
import '../../core/providers/core_providers.dart';
import '../auth/presentation/providers/session_provider.dart';
import '../patients/presentation/providers/patients_providers.dart';

typedef AskAssistant = Future<Map<String, dynamic>> Function(
    String patient, Map<String, dynamic> message, CancelToken cancel);
final askAssistantProvider = Provider<AskAssistant>((ref) =>
    (patient, message, cancel) => guardApiCall(() async => (await ref
            .read(apiClientProvider)
            .dio
            .post<Map<String, dynamic>>('/patients/$patient/assistant/messages',
                data: message, cancelToken: cancel))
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
  final _messages = <Map<String, String>>[];
  List<String> _sources = [];
  final _scroll = ScrollController();

  void _clearChat() {
    _epoch++;
    _cancel?.cancel();
    _question.clear();
    _messages.clear();
    _sources = [];
    _error = null;
    _busy = false;
  }

  @override
  void didUpdateWidget(covariant AssistantScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.patientId != widget.patientId) _clearChat();
  }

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
    _scroll.dispose();
    _question.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      setState(_clearChat);
      ref.invalidate(patientDetailProvider(widget.patientId));
    }
  }

  Future<void> _ask() async {
    if (_busy || !_form.currentState!.validate()) return;
    final patient = ref.read(patientDetailProvider(widget.patientId));
    if (patient.isLoading || patient.hasError || !patient.hasValue) return;
    final text = _question.text.trim();
    final history = _messages
        .skip(_messages.length > 8 ? _messages.length - 8 : 0)
        .map((m) => Map<String, String>.of(m))
        .toList();
    setState(() {
      _busy = true;
      _error = null;
      _messages.add({'role': 'user', 'content': text});
      _sources = [];
      _question.clear();
    });
    FocusManager.instance.primaryFocus?.unfocus();
    final epoch = ++_epoch;
    final cancel = _cancel = CancelToken();
    try {
      final result = await ref.read(askAssistantProvider)(
          widget.patientId, {'text': text, 'history': history}, cancel);
      if (!mounted || epoch != _epoch) return;
      if (result['answer'] is! String ||
          (result['answer'] as String).trim().isEmpty) {
        throw const FormatException('Missing assistant answer');
      }
      _messages
          .add({'role': 'assistant', 'content': result['answer'] as String});
      _sources =
          (result['sources'] as List? ?? []).whereType<String>().toList();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && epoch == _epoch && _scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    } catch (e) {
      if (!mounted || epoch != _epoch) return;
      _messages.removeLast();
      _question.text = text;
      _error = e is ApiException && e.statusCode == 429
          ? 'Alcanzaste el límite de 40 mensajes por hora. Vuelve a intentarlo más tarde.'
          : e is ApiException
              ? e.message
              : 'No pudimos consultar el asistente. Puedes reintentar con conexión.';
      if (e is ApiException && [401, 403, 404].contains(e.statusCode)) {
        _clearChat();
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
      setState(_clearChat);
    });
    ref.listen(patientDetailProvider(widget.patientId), (previous, next) {
      if (next.hasError ||
          (previous?.hasValue == true &&
              next.hasValue &&
              previous?.valueOrNull?.role != next.valueOrNull?.role)) {
        setState(_clearChat);
      }
    });
    final patient = ref.watch(patientDetailProvider(widget.patientId));
    final background = SectionTone.chat.background(context);
    final compactTitle = MediaQuery.sizeOf(context).width < 480 &&
        MediaQuery.textScalerOf(context).scale(22) > 30;
    return Scaffold(
        backgroundColor: background,
        appBar: AppBar(
          backgroundColor: background,
          title: Text(compactTitle ? 'Asistente' : 'Asistente AgeCare'),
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
                    child: Column(children: [
                      Expanded(
                          child: ListView(
                              controller: _scroll,
                              padding: const EdgeInsets.all(12),
                              children: [
                            Text(p.fullName,
                                style: Theme.of(context).textTheme.titleLarge),
                            const SizedBox(height: 8),
                            const Text(
                                'El asistente no reemplaza a un profesional de salud',
                                style: TextStyle(fontWeight: FontWeight.w700)),
                            const Text(
                                'Responde con lo que está registrado y puede equivocarse: comprueba los registros antes de actuar. No diagnostica ni prescribe.'),
                            const SizedBox(height: 8),
                            const Text(
                                'Para responder, AgeCare puede enviar a NVIDIA datos del círculo y de esta conversación. Evita incluir datos de contacto.'),
                            const SizedBox(height: 12),
                            Wrap(spacing: 8, runSpacing: 4, children: [
                              for (final prompt in const [
                                '¿Qué medicinas tiene hoy?',
                                '¿Qué actividades hay hoy?',
                                '¿Cuándo es el próximo control?',
                                '¿Cómo invito a un familiar?'
                              ])
                                ActionChip(
                                    backgroundColor:
                                        SectionTone.chat.tint(context),
                                    label: Text(prompt),
                                    onPressed: _busy
                                        ? null
                                        : () {
                                            _question.text = prompt;
                                            _ask();
                                          }),
                            ]),
                            for (final m in _messages)
                              Align(
                                  alignment: m['role'] == 'user'
                                      ? Alignment.centerRight
                                      : Alignment.centerLeft,
                                  child: Semantics(
                                      label: m['role'] == 'user'
                                          ? 'Tu mensaje'
                                          : 'Asistente',
                                      child: Card(
                                          color: m['role'] == 'user'
                                              ? SectionTone.chat.tint(context)
                                              : null,
                                          child: Padding(
                                              padding: const EdgeInsets.all(12),
                                              child: SelectableText(
                                                  m['content']!))))),
                            if (_sources.isNotEmpty) ...[
                              const Text('Fuentes consultadas'),
                              for (final source in _sources) Text(source),
                            ],
                          ])),
                      SafeArea(
                          top: false,
                          child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Form(
                                        key: _form,
                                        child: TextFormField(
                                            key:
                                                const Key('assistant-question'),
                                            controller: _question,
                                            enabled: !_busy,
                                            minLines: 1,
                                            maxLines: 2,
                                            maxLength: 500,
                                            decoration: const InputDecoration(
                                                labelText:
                                                    '¿Qué quieres consultar?'),
                                            validator: (v) => v == null ||
                                                    v.trim().isEmpty
                                                ? 'Escribe una pregunta.'
                                                : v.trim().length > 500
                                                    ? 'Usa hasta 500 caracteres.'
                                                    : null)),
                                    const SizedBox(height: 12),
                                    ElevatedButton(
                                        key: const Key('assistant-send'),
                                        onPressed: _busy ? null : _ask,
                                        child: Text(_busy
                                            ? 'Consultando…'
                                            : 'Consultar')),
                                    if (_error != null)
                                      Padding(
                                          padding:
                                              const EdgeInsets.only(top: 16),
                                          child: Semantics(
                                              liveRegion: true,
                                              child: Text(_error!))),
                                  ]))),
                    ])))));
  }
}
