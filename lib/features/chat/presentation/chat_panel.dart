import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/core_providers.dart';
import '../data/chat_repository.dart';
import 'chat_controller.dart';

final chatRepositoryProvider = Provider<ChatRepository>(
    (ref) => ApiChatRepository(ref.watch(apiClientProvider)));

class ChatPanel extends ConsumerStatefulWidget {
  final String patientId;
  final VoidCallback onAccessLost;
  final ValueChanged<bool> onDraftChanged;
  const ChatPanel(
      {super.key,
      required this.patientId,
      required this.onAccessLost,
      required this.onDraftChanged});
  @override
  ConsumerState<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends ConsumerState<ChatPanel>
    with WidgetsBindingObserver {
  final _draft = TextEditingController();
  late final ChatController _chat;
  Timer? _poll;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _draft.addListener(_draftChanged);
    _chat = ChatController(
        repository: ref.read(chatRepositoryProvider),
        patientId: widget.patientId,
        onAccessLost: widget.onAccessLost);
    _chat.addListener(_changed);
    unawaited(_chat.load());
    _startPolling();
  }

  void _draftChanged() => widget.onDraftChanged(_draft.text.isNotEmpty);
  void _changed() {
    if (_chat.denied) _draft.clear();
    if (mounted) setState(() {});
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_chat.page == 1) unawaited(_chat.load());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_chat.load());
      _startPolling();
    } else {
      _poll?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _chat.removeListener(_changed);
    _chat.dispose();
    _draft.removeListener(_draftChanged);
    _draft.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    FocusScope.of(context).unfocus();
    final sent = await _chat.send(_draft.text);
    if (mounted && sent) _draft.clear();
  }

  Future<void> _discardRetry() async {
    final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Descartar el reintento'),
                content: const Text(
                    'El mensaje puede haber llegado al servidor. Esto solo descarta el reintento de este dispositivo; no borra mensajes enviados.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Volver')),
                  TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Descartar reintento'))
                ]));
    if (discard == true && mounted) _chat.discardRetry();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, limits) {
      final compact = limits.maxHeight < 650;
      return Column(children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(children: [
              const Expanded(
                  child: Text('Chat del círculo',
                      style: TextStyle(fontWeight: FontWeight.bold))),
              IconButton(
                  key: const Key('chat-refresh'),
                  tooltip: 'Actualizar chat',
                  onPressed: _chat.loading || _chat.sending
                      ? null
                      : () => _chat.load(),
                  icon: const Icon(Icons.refresh)),
            ])),
        if (!compact)
          const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                  'Visible para los integrantes autorizados. Se actualiza cada 15 segundos mientras estás aquí.')),
        if (_chat.error != null)
          Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_chat.error!,
                  key: const Key('chat-load-error'),
                  semanticsLabel: _chat.error)),
        if (_chat.loading) const LinearProgressIndicator(),
        if (_chat.page > 1 || _chat.messages.length == 30)
          Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                    key: const Key('chat-newer'),
                    onPressed: _chat.page > 1 && !_chat.loading
                        ? () => _chat.load(requestedPage: _chat.page - 1)
                        : null,
                    child: const Text('Más recientes')),
                Text('Página ${_chat.page}'),
                TextButton(
                    key: const Key('chat-older'),
                    onPressed: _chat.messages.length == 30 && !_chat.loading
                        ? () => _chat.load(requestedPage: _chat.page + 1)
                        : null,
                    child: const Text('Anteriores')),
              ]),
        Expanded(
            child: _chat.messages.isEmpty
                ? Center(
                    child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(_chat.loading
                            ? 'Cargando mensajes…'
                            : _chat.error != null
                                ? 'No hay historial disponible para mostrar.'
                                : _chat.page == 1
                                    ? 'Todavía no hay mensajes en este círculo.'
                                    : 'No hay más mensajes en esta página.')))
                : ListView.builder(
                    key: const Key('chat-messages'),
                    reverse: true,
                    padding: const EdgeInsets.all(16),
                    itemCount: _chat.messages.length,
                    itemBuilder: (context, index) {
                      final m =
                          _chat.messages[_chat.messages.length - 1 - index];
                      final local = MaterialLocalizations.of(context);
                      return Align(
                          alignment: m.isMine
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                              key: Key('message-${m.id}'),
                              constraints: const BoxConstraints(maxWidth: 560),
                              margin: const EdgeInsets.only(bottom: 12),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                  color: m.isMine
                                      ? Theme.of(context)
                                          .colorScheme
                                          .primaryContainer
                                      : Theme.of(context)
                                          .colorScheme
                                          .surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(12)),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(m.authorLabel,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold)),
                                    if (m.text.isNotEmpty)
                                      SelectableText(m.text),
                                    if (m.attachmentKind != null)
                                      Text(!m.canViewAttachment
                                          ? 'Adjunto restringido por permisos.'
                                          : m.attachmentKind == 'image'
                                              ? 'Imagen adjunta. Su visualización móvil está pendiente.'
                                              : 'Audio adjunto. Su reproducción móvil está pendiente.'),
                                    const SizedBox(height: 4),
                                    Text(
                                        '${local.formatCompactDate(m.createdAt)} ${local.formatTimeOfDay(TimeOfDay.fromDateTime(m.createdAt))}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall),
                                  ])));
                    })),
        if (_chat.loaded && !_chat.canSend && _chat.error == null)
          const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Tu permiso en este círculo es de solo lectura.')),
        if (_chat.canSend)
          ConstrainedBox(
              constraints: BoxConstraints(maxHeight: limits.maxHeight * .5),
              child: SingleChildScrollView(child: _composer(compact))),
      ]);
    });
  }

  Widget _composer(bool compact) => SafeArea(
      top: false,
      child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_chat.sendError != null)
              Text(_chat.sendError!, key: const Key('chat-send-error')),
            TextField(
                key: const Key('chat-draft'),
                controller: _draft,
                maxLength: 2000,
                minLines: 1,
                maxLines: compact ? 2 : 4,
                readOnly: _chat.sending || _chat.hasPendingSend,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                    labelText: 'Mensaje al círculo',
                    hintText: 'Escribe tu mensaje')),
            ElevatedButton(
                key: const Key('chat-send'),
                onPressed: _chat.sending || _chat.loading ? null : _send,
                child: Text(_chat.sending
                    ? 'Confirmando envío…'
                    : _chat.hasPendingSend
                        ? 'Reintentar mismo envío'
                        : 'Enviar mensaje')),
            if (_chat.hasPendingSend && !_chat.sending)
              TextButton(
                  onPressed: _discardRetry,
                  child: const Text('Descartar reintento')),
          ])));
}
