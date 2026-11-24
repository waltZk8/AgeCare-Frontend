import '../../moderation/report_action.dart';
import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/core_providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/request_id.dart';
import '../../photos/photos_panel.dart';
import '../../photos/photo_recovery.dart';
import '../data/chat_media_repository.dart';
import '../data/chat_repository.dart';
import 'chat_controller.dart';
import 'chat_media_dialogs.dart';

final chatRepositoryProvider = Provider<ChatRepository>(
    (ref) => ApiChatRepository(ref.watch(apiClientProvider)));

class ChatPanel extends ConsumerStatefulWidget {
  final String patientId;
  final String? initialDraft;
  final String? initialTemplate;
  final VoidCallback onAccessLost;
  final ValueChanged<bool> onDraftChanged;
  final bool allowPhoto;
  const ChatPanel(
      {super.key,
      required this.patientId,
      this.initialDraft,
      this.initialTemplate,
      this.allowPhoto = false,
      required this.onAccessLost,
      required this.onDraftChanged});
  @override
  ConsumerState<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends ConsumerState<ChatPanel>
    with WidgetsBindingObserver {
  final _draft = TextEditingController();
  late String? _template = widget.initialTemplate;
  late final ChatController _chat;
  Timer? _poll;
  bool _voiceDraft = false;
  String? _activeVoice;
  final _photoRequest = CancelToken();
  MemoryImage? _photo;
  bool _photoBusy = false;
  String? _photoId, _photoError;
  double? _photoProgress;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final initial = widget.initialDraft;
    if (initial != null) {
      _draft.text = initial;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _draftChanged();
      });
    }
    _draft.addListener(_draftChanged);
    _chat = ChatController(
        repository: ref.read(chatRepositoryProvider),
        patientId: widget.patientId,
        onAccessLost: widget.onAccessLost);
    _chat.addListener(_changed);
    unawaited(_chat.load());
    _startPolling();
  }

  void _draftChanged() => widget.onDraftChanged(
        _voiceDraft ||
            _photo != null ||
            _photoBusy ||
            _draft.text.trim().isNotEmpty,
      );
  void _changed() {
    if (_chat.denied || _chat.error != null) _activeVoice = null;
    if (_photo != null &&
        _chat.loaded &&
        !_chat.loading &&
        !_chat.canSend &&
        _chat.error == null) {
      _clearPhoto();
      _draftChanged();
    }
    if (_chat.denied) {
      _voiceDraft = false;
      _photoRequest.cancel();
      _clearPhoto();
      _draft.clear();
      _draftChanged();
    }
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
    _photoRequest.cancel();
    _clearPhoto();
    super.dispose();
  }

  Future<void> _send() async {
    FocusScope.of(context).unfocus();
    final message = _draft.text.trim();
    final sent = await _chat.send(
      message.isEmpty ? '' : '${_template ?? ''}$message',
    );
    if (mounted && sent) {
      _draft.clear();
      setState(() => _template = null);
    }
  }

  void _voiceNote() {
    if (!_chat.canSend ||
        _chat.loading ||
        _chat.sending ||
        _chat.hasPendingSend) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _activeVoice = null;
      _voiceDraft = true;
    });
    _draftChanged();
  }

  void _closeVoice({bool sent = false}) {
    setState(() => _voiceDraft = false);
    _draftChanged();
    if (sent) unawaited(_chat.load(requestedPage: 1));
  }

  void _clearPhoto() {
    final image = _photo;
    if (image != null) unawaited(image.evict());
    _photo = null;
    _photoId = null;
  }

  Future<void> _pickPhoto() async {
    if (_photoBusy || !_chat.canSend || _chat.loading || _chat.hasPendingSend) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _activeVoice = null;
      _photoBusy = true;
      _photoProgress = null;
      _photoError = null;
    });
    _draftChanged();
    try {
      final bytes = await chooseCirclePhoto(
          ref, widget.patientId, 'chat', ref.read(photoPickerProvider));
      if (!mounted ||
          bytes == null ||
          _chat.denied ||
          (!_chat.canSend && _chat.error == null) ||
          !widget.allowPhoto) {
        return;
      }
      _photo = MemoryImage(bytes);
      _photoId = newRequestId();
    } catch (error) {
      if (mounted) {
        _photoError = error is FormatException
            ? error.message
            : 'No se pudo seleccionar la foto.';
      }
    } finally {
      if (mounted) {
        setState(() => _photoBusy = false);
        _draftChanged();
      }
    }
  }

  Future<void> _sendPhoto() async {
    final image = _photo;
    final id = _photoId;
    if (_photoBusy ||
        image == null ||
        id == null ||
        !_chat.canSend ||
        _chat.loading) {
      return;
    }
    setState(() {
      _photoBusy = true;
      _photoProgress = null;
      _photoError = null;
    });
    try {
      await ref.read(chatMediaRepositoryProvider).sendPhoto(
        widget.patientId,
        id,
        image.bytes,
        _photoRequest,
        progress: (sent, total) {
          if (mounted && total > 0) {
            setState(() => _photoProgress = sent / total);
          }
        },
      );
      if (!mounted) return;
      _clearPhoto();
      _photoError = 'Foto enviada.';
      unawaited(_chat.load(requestedPage: 1));
    } catch (error) {
      if (!mounted) return;
      if (error is ApiException && [401, 403, 404].contains(error.statusCode)) {
        _clearPhoto();
        unawaited(_chat.load());
      }
      _photoError = switch (error) {
        FormatException(:final message) => message,
        ApiException(:final message) => message,
        _ => 'No pudimos confirmar el envío. Puedes reintentar la misma foto.',
      };
    } finally {
      if (mounted) {
        setState(() => _photoBusy = false);
        _draftChanged();
      }
    }
  }

  Widget _photoComposer(MemoryImage image) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              const Text('Foto para los integrantes autorizados del círculo'),
              Image(
                image: image,
                height: 180,
                fit: BoxFit.contain,
                semanticLabel: 'Vista previa de la foto',
                errorBuilder: (_, __, ___) =>
                    const Text('No pudimos mostrar la foto.'),
              ),
              if (_photoBusy)
                LinearProgressIndicator(
                    value: _photoProgress == 1 ? null : _photoProgress),
              if (_photoError != null)
                Semantics(liveRegion: true, child: Text(_photoError!)),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: _photoBusy
                        ? null
                        : () {
                            setState(() {
                              _clearPhoto();
                              _photoError = null;
                            });
                            _draftChanged();
                          },
                    child: const Text('Cancelar'),
                  ),
                  FilledButton(
                    onPressed: _photoBusy || _chat.loading || !_chat.canSend
                        ? null
                        : _sendPhoto,
                    child: Text(_photoBusy
                        ? 'Confirmando envío…'
                        : _photoError != null
                            ? 'Reintentar envío'
                            : 'Enviar foto'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );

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
      // En teléfono el espacio es para los mensajes: la nota larga se guarda
      // detrás del icono de ayuda y el título ocupa una sola línea.
      final compact = limits.maxHeight < 760;
      const note =
          'Visible para los integrantes autorizados. Se actualiza cada 15 segundos mientras estás aquí.';
      return Column(children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
            child: Row(children: [
              const Expanded(
                  child: Text('Chat del círculo',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 17))),
              if (compact)
                IconButton(
                    tooltip: note,
                    onPressed: () =>
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text(note)),
                        ),
                    icon: const Icon(Icons.info_outline)),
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
              padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(note)),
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
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                  color: m.isMine
                                      ? AppColors.chatSoft
                                      : Colors.white,
                                  border: Border.all(
                                      color: m.isMine
                                          ? AppColors.blueSoft
                                          : AppColors.border),
                                  boxShadow: const [
                                    BoxShadow(
                                        color: AppColors.cardShadow,
                                        blurRadius: 6,
                                        offset: Offset(0, 2)),
                                  ],
                                  borderRadius: BorderRadius.only(
                                      topLeft: const Radius.circular(16),
                                      topRight: const Radius.circular(16),
                                      bottomLeft: Radius.circular(
                                          m.isMine ? 16 : 4),
                                      bottomRight: Radius.circular(
                                          m.isMine ? 4 : 16))),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(m.authorLabel,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold)),
                                    if (!m.isMine)
                                      ReportAction(
                                          contentType: 'message',
                                          contentRef: m.id),
                                    if (m.text.isNotEmpty)
                                      SelectableText(m.text),
                                    if (m.attachmentKind != null)
                                      if (!m.canViewAttachment ||
                                          kIsWeb ||
                                          _chat.error != null)
                                        const Text(
                                            'Adjunto no disponible en esta vista.')
                                      else if (m.attachmentKind == 'audio' &&
                                          _activeVoice == m.id)
                                        ChatAttachmentDialog(
                                          key: ValueKey(m.id),
                                          patientId: widget.patientId,
                                          message: m,
                                          onClose: () => setState(
                                              () => _activeVoice = null),
                                        )
                                      else if (m.attachmentKind == 'image')
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            InkWell(
                                                onTap: _voiceDraft ||
                                                        _photo != null ||
                                                        _photoBusy
                                                    ? null
                                                    : () => _openImage(m),
                                                child: ChatAttachmentDialog(
                                                  key: ValueKey(
                                                      'preview-${m.id}'),
                                                  patientId: widget.patientId,
                                                  message: m,
                                                  photoPreview: true,
                                                )),
                                            TextButton(
                                              key: Key(
                                                  'chat-attachment-${m.id}'),
                                              onPressed: _voiceDraft ||
                                                      _photo != null ||
                                                      _photoBusy
                                                  ? null
                                                  : () => _openImage(m),
                                              child: const Text('Ver foto'),
                                            ),
                                          ],
                                        )
                                      else
                                        TextButton.icon(
                                          key: Key('chat-attachment-${m.id}'),
                                          icon: Icon(m.attachmentKind == 'audio'
                                              ? Icons.play_arrow
                                              : Icons.photo_outlined),
                                          label: Text(
                                              m.attachmentKind == 'audio'
                                                  ? 'Nota de voz'
                                                  : 'Ver foto'),
                                          onPressed: _voiceDraft ||
                                                  _photo != null ||
                                                  _photoBusy
                                              ? null
                                              : () {
                                                  if (m.attachmentKind ==
                                                      'audio') {
                                                    setState(() =>
                                                        _activeVoice = m.id);
                                                  } else {
                                                    setState(() =>
                                                        _activeVoice = null);
                                                    showDialog<void>(
                                                      context: context,
                                                      builder: (_) =>
                                                          ChatAttachmentDialog(
                                                        patientId:
                                                            widget.patientId,
                                                        message: m,
                                                      ),
                                                    );
                                                  }
                                                },
                                        ),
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
        if (_chat.canSend || (_photo != null && !_chat.denied))
          ConstrainedBox(
              constraints: BoxConstraints(maxHeight: limits.maxHeight * .5),
              child: SingleChildScrollView(
                child: _voiceDraft
                    ? InlineVoiceComposer(
                        patientId: widget.patientId,
                        onClose: _closeVoice,
                        onSent: () => _closeVoice(sent: true),
                      )
                    : _photo != null
                        ? _photoComposer(_photo!)
                        : _composer(compact),
              )),
      ]);
    });
  }

  void _openImage(ChatMessage message) {
    setState(() => _activeVoice = null);
    showDialog<void>(
        context: context,
        builder: (_) => ChatAttachmentDialog(
            patientId: widget.patientId, message: message));
  }

  Widget _composer(bool compact) => DecoratedBox(
      // La zona de escritura se apoya en una superficie propia para separarla
      // de los mensajes sin añadir una línea dura.
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border)),
        boxShadow: [
          BoxShadow(
              color: AppColors.cardShadow,
              blurRadius: 10,
              offset: Offset(0, -2)),
        ],
      ),
      child: SafeArea(
      top: false,
      child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_chat.sendError != null)
              Text(_chat.sendError!, key: const Key('chat-send-error')),
            if (_photoError != null)
              Semantics(liveRegion: true, child: Text(_photoError!)),
            TextField(
                key: const Key('chat-draft'),
                controller: _draft,
                maxLength: 2000 - (_template?.length ?? 0),
                minLines: 1,
                maxLines: compact ? 2 : 4,
                readOnly: _chat.sending || _chat.hasPendingSend,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                    labelText:
                        _template?.trim().replaceFirst(RegExp(r':$'), '') ??
                            'Mensaje al círculo',
                    hintText: _template == null
                        ? 'Escribe tu mensaje'
                        : 'Escribe lo que quieres compartir')),
            Row(children: [
              if (!kIsWeb && widget.allowPhoto)
                IconButton(
                  key: const Key('chat-photo'),
                  tooltip: hasCircleRecovery(ref, widget.patientId, 'chat')
                      ? 'Recuperar foto seleccionada'
                      : 'Adjuntar foto',
                  onPressed: _photoBusy ||
                          _chat.sending ||
                          _chat.loading ||
                          _chat.hasPendingSend
                      ? null
                      : _pickPhoto,
                  icon: const Icon(Icons.photo_outlined),
                ),
              if (!kIsWeb)
                IconButton(
                  key: const Key('chat-voice'),
                  tooltip: 'Grabar nota de voz',
                  onPressed: _photoBusy ||
                          _chat.sending ||
                          _chat.loading ||
                          _chat.hasPendingSend
                      ? null
                      : _voiceNote,
                  icon: const Icon(Icons.mic_none),
                ),
              Expanded(
                  child: ElevatedButton(
                      key: const Key('chat-send'),
                      onPressed: _photoBusy || _chat.sending || _chat.loading
                          ? null
                          : _send,
                      child: Text(_chat.sending
                          ? 'Confirmando envío…'
                          : _chat.hasPendingSend
                              ? 'Reintentar mismo envío'
                              : 'Enviar mensaje'))),
            ]),
            if (_chat.hasPendingSend && !_chat.sending)
              TextButton(
                  onPressed: _discardRetry,
                  child: const Text('Descartar reintento')),
          ]))));
}
