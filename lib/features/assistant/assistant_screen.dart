import '../../core/diagnostics/usage_events.dart';
import '../../core/domain/enums.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../core/theme/section_widgets.dart';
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

typedef ReadAssistant = Future<Map<String, dynamic>> Function(String path);
final readAssistantProvider = Provider<ReadAssistant>((ref) => (path) =>
    guardApiCall(() async =>
        (await ref.read(apiClientProvider).dio.get<Map<String, dynamic>>(path))
            .data!));

/// Registro sobre el que se abre el asistente («Preguntar sobre esto»).
class AssistantTopic {
  final String kind, id, label;
  const AssistantTopic(
      {required this.kind, required this.id, required this.label});
}

class AssistantScreen extends ConsumerStatefulWidget {
  final String patientId;
  final bool inSheet;
  final AssistantTopic? about;
  final String? initialQuestion;
  const AssistantScreen(
      {super.key,
      required this.patientId,
      this.inSheet = false,
      this.about,
      this.initialQuestion});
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
  String? _conversationId;
  String? _pendingInitialQuestion;
  AssistantTopic? _about;
  List<Map<String, dynamic>>? _past;

  void _clearChat() {
    _conversationId = null;
    _pendingInitialQuestion = null;
    _about = null;
    _past = null;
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
    _about = widget.about;
    _pendingInitialQuestion = widget.initialQuestion;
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

  void _submitInitialQuestion() {
    final epoch = _epoch;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final question = _pendingInitialQuestion;
      if (!mounted || epoch != _epoch || question == null || _busy) return;
      final patient = ref.read(patientDetailProvider(widget.patientId));
      if (patient.isLoading || patient.hasError || !patient.hasValue) return;
      _pendingInitialQuestion = null;
      _question.text = question;
      _ask();
    });
  }

  Future<void> _ask() async {
    if (_busy || _form.currentState?.validate() != true) return;
    final patient = ref.read(patientDetailProvider(widget.patientId));
    if (patient.isLoading || patient.hasError || !patient.hasValue) return;
    final text = _question.text.trim();
    final history = _messages
        .skip(_messages.length > 8 ? _messages.length - 8 : 0)
        .map((m) => Map<String, String>.of(m))
        .toList();
    setState(() {
      _pendingInitialQuestion = null;
      _busy = true;
      _error = null;
      _messages.add({'role': 'user', 'content': text});
      _sources = [];
      _past = null;
      _question.clear();
    });
    FocusManager.instance.primaryFocus?.unfocus();
    final epoch = ++_epoch;
    final cancel = _cancel = CancelToken();
    try {
      final about = _about;
      final result = await ref.read(askAssistantProvider)(
          widget.patientId,
          {
            'text': text,
            'history': history,
            if (_conversationId != null) 'conversation_id': _conversationId,
            if (about != null)
              'context_ref': {'kind': about.kind, 'id': about.id},
          },
          cancel);
      if (!mounted || epoch != _epoch) return;
      if (result['answer'] is! String ||
          (result['answer'] as String).trim().isEmpty) {
        throw const FormatException('Missing assistant answer');
      }
      _conversationId = result['conversation_id'] as String?;
      _about = null;
      _messages
          .add({'role': 'assistant', 'content': result['answer'] as String});
      _sources =
          (result['sources'] as List? ?? []).whereType<String>().toList();
      _scrollToEnd(epoch);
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

  /// Lee del servidor; descarta la respuesta si cambió la cuenta o el círculo.
  Future<Map<String, dynamic>?> _read(String path) async {
    final epoch = ++_epoch;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await ref.read(readAssistantProvider)(path);
      return mounted && epoch == _epoch ? data : null;
    } catch (e) {
      if (mounted && epoch == _epoch) {
        _error = e is ApiException
            ? e.message
            : 'No pudimos cargar tus conversaciones. Puedes reintentar.';
      }
      return null;
    } finally {
      if (mounted && epoch == _epoch) setState(() => _busy = false);
    }
  }

  Future<void> _showPast() async {
    final data =
        await _read('/patients/${widget.patientId}/assistant/conversations');
    if (data == null) return;
    setState(() => _past = (data['items'] as List? ?? [])
        .whereType<Map<String, dynamic>>()
        .toList());
  }

  Future<void> _open(String conversation) async {
    final data = await _read('/assistant/conversations/$conversation/messages');
    if (data == null) return;
    final items = (data['items'] as List? ?? [])
        .whereType<Map<String, dynamic>>()
        .toList();
    setState(() {
      _past = null;
      _about = null;
      _conversationId = conversation;
      _messages
        ..clear()
        ..addAll(items
            .map((m) => {'role': '${m['sender']}', 'content': '${m['text']}'}));
      _sources = items.isEmpty
          ? []
          : (items.last['sources'] as List? ?? []).whereType<String>().toList();
    });
    _scrollToEnd(_epoch);
  }

  void _scrollToEnd(int epoch) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && epoch == _epoch && _scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });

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
    if (_pendingInitialQuestion != null &&
        patient.hasValue &&
        !patient.isLoading &&
        !patient.hasError) {
      _submitInitialQuestion();
    }
    final background = SectionTone.assistant.background(context);
    final compactTitle = MediaQuery.sizeOf(context).width < 480 &&
        MediaQuery.textScalerOf(context).scale(22) > 30;
    return Scaffold(
        backgroundColor: background,
        appBar: AppBar(
          backgroundColor: background,
          title: SectionHeading(
              title: compactTitle ? 'Asistente' : 'Asistente AgeCare',
              icon: Icons.auto_awesome_outlined,
              tone: SectionTone.assistant,
              compact: true,
              singleLine: true),
          leading: widget.inSheet ? const CloseButton() : null,
          actions: [
            if (_messages.isNotEmpty)
              IconButton(
                  key: const Key('assistant-new'),
                  tooltip: 'Nueva conversación',
                  onPressed: _busy ? null : () => setState(_clearChat),
                  icon: const Icon(Icons.add_comment_outlined)),
            IconButton(
                key: const Key('assistant-history'),
                tooltip: 'Conversaciones anteriores',
                onPressed: _busy || !patient.hasValue ? null : _showPast,
                icon: const Icon(Icons.history)),
          ],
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
                                'Puede equivocarse: comprueba los registros antes de actuar. No envíes datos privados al asistente.'),
                            const SizedBox(height: 12),
                            if (_past != null) ...[
                              Text('Conversaciones anteriores',
                                  style:
                                      Theme.of(context).textTheme.titleMedium),
                              if (_past!.isEmpty)
                                const Text('Todavía no hay conversaciones.'),
                              for (final row in _past!)
                                ListTile(
                                    title: Text('${row['title']}'),
                                    subtitle: Text('${row['last_message_at']}'
                                        .split('T')
                                        .first),
                                    onTap: _busy
                                        ? null
                                        : () =>
                                            _open('${row['conversation_id']}')),
                              TextButton(
                                  onPressed: () => setState(() => _past = null),
                                  child: const Text('Cerrar la lista')),
                            ],
                            if (_about != null)
                              Align(
                                  alignment: Alignment.centerLeft,
                                  child: InputChip(
                                      label: Text('Sobre: ${_about!.label}'),
                                      onDeleted: () =>
                                          setState(() => _about = null))),
                            Wrap(spacing: 8, runSpacing: 4, children: [
                              for (final (prompt, clearReference) in [
                                for (final existing in const [
                                  '¿Qué medicinas tiene hoy?',
                                  '¿Qué actividades hay hoy?',
                                  '¿Cuándo es el próximo control?',
                                  '¿Se ha saltado alguna medicina?',
                                  'Resume cómo estuvo esta semana',
                                  '¿Cómo invito a un familiar?'
                                ])
                                  (existing, false),
                                ('Resumen de hoy', true),
                                ('Resumen de la semana', true),
                                (
                                  p.role == RoleType.elder
                                      ? '¿Cómo dormí anoche?'
                                      : '¿Cómo durmió anoche?',
                                  true
                                ),
                              ])
                                ActionChip(
                                    backgroundColor:
                                        SectionTone.chat.tint(context),
                                    label: Text(prompt),
                                    onPressed: _busy
                                        ? null
                                        : () {
                                            if (clearReference) _about = null;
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
                                              ? SectionTone.assistant
                                                  .strongTint(context)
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
                                            maxLength: 2000,
                                            decoration: const InputDecoration(
                                                labelText: 'Tu pregunta'),
                                            validator: (v) => v == null ||
                                                    v.trim().isEmpty
                                                ? 'Escribe una pregunta.'
                                                : v.trim().length > 2000
                                                    ? 'Usa hasta 2000 caracteres.'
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
