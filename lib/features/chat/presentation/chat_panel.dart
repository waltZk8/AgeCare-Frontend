import '../../moderation/report_action.dart';
import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/core_providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/section_widgets.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/request_id.dart';
import '../../photos/photos_panel.dart';
import '../../photos/photo_recovery.dart';
import '../data/chat_media_repository.dart';
import '../data/chat_repository.dart';
import 'chat_controller.dart';
import 'chat_media_dialogs.dart';
import 'message_reader.dart';
import 'dictation_control.dart';

final chatRepositoryProvider = Provider<ChatRepository>(
    (ref) => ApiChatRepository(ref.watch(apiClientProvider)));

class ChatPanel extends ConsumerStatefulWidget {
  final String patientId;
  final String? initialDraft;
  final String? initialTemplate;
  final VoidCallback onAccessLost;
  final ValueChanged<bool> onDraftChanged;
  final bool allowPhoto;
  final bool elder;
  final Widget? sectionSwitch;
  const ChatPanel(
      {super.key,
      required this.patientId,
      this.initialDraft,
      this.initialTemplate,
      this.allowPhoto = false,
      this.elder = false,
      this.sectionSwitch,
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
  late final MessageReader _reader;
  Timer? _poll;
  bool _voiceDraft = false;
  bool _dictating = false;
  bool _dictationPending = false;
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
    _reader = MessageReader(ref.read(messageSpeakerFactoryProvider)());
    _reader.addListener(_readerChanged);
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
            _dictating ||
            _dictationPending ||
            _photo != null ||
            _photoBusy ||
            _draft.text.trim().isNotEmpty,
      );
  void _readerChanged() {
    if (mounted) setState(() {});
  }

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
      _dictating = false;
      _dictationPending = false;
      unawaited(_reader.stop());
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
      unawaited(_reader.stop());
      _poll?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _reader.removeListener(_readerChanged);
    _reader.dispose();
    _chat.removeListener(_changed);
    _chat.dispose();
    _draft.removeListener(_draftChanged);
    _draft.dispose();
    _photoRequest.cancel();
    _clearPhoto();
    super.dispose();
  }

  Future<void> _send() async {
    if (_dictating) return;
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
    if (_dictating) return;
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
    if (_dictating) return;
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
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final compact = limits.maxHeight < 760;
      final tight = limits.maxHeight < 340;
      const note =
          'Visible para los integrantes autorizados. Se actualiza cada 15 segundos mientras estás aquí.';
      final stackedTabs = widget.sectionSwitch != null &&
          !tight &&
          limits.maxWidth < 420 &&
          MediaQuery.textScalerOf(context).scale(16) > 21;
      return Column(children: [
        if (stackedTabs)
          Align(alignment: Alignment.centerLeft, child: widget.sectionSwitch!),
        Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
            child: Row(children: [
              Expanded(
                child: (stackedTabs ? null : widget.sectionSwitch) ??
                    SectionHeading(
                      title: tight ? 'Chat' : 'Chat del círculo',
                      icon: Icons.chat_outlined,
                      tone: SectionTone.chat,
                      compact: true,
                      singleLine: true,
                    ),
              ),
              if (compact && !tight)
                IconButton(
                    tooltip: note,
                    onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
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
              padding: EdgeInsets.fromLTRB(16, 0, 16, 4), child: Text(note)),
        if (_chat.error != null && _chat.messages.isNotEmpty)
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: limits.maxHeight * .28),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Semantics(
                liveRegion: true,
                child: Text(_chat.error!, key: const Key('chat-load-error')),
              ),
            ),
          ),
        if (_chat.loading) const LinearProgressIndicator(),
        if (_chat.page > 1 || _chat.messages.length == 30)
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(
                key: const Key('chat-newer'),
                tooltip: 'Más recientes',
                onPressed: _chat.page > 1 && !_chat.loading
                    ? () => _chat.load(requestedPage: _chat.page - 1)
                    : null,
                icon: const Icon(Icons.chevron_left)),
            Text('Página ${_chat.page}'),
            IconButton(
                key: const Key('chat-older'),
                tooltip: 'Anteriores',
                onPressed: _chat.messages.length == 30 && !_chat.loading
                    ? () => _chat.load(requestedPage: _chat.page + 1)
                    : null,
                icon: const Icon(Icons.chevron_right)),
          ]),
        Expanded(
            child: _chat.error != null && _chat.messages.isEmpty
                ? SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child:
                        Text(_chat.error!, key: const Key('chat-load-error')))
                : _chat.messages.isEmpty
                    ? Center(
                        child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Text(_chat.loading
                                ? 'Cargando mensajes…'
                                : _chat.page == 1
                                    ? 'Todavía no hay mensajes en este círculo.'
                                    : 'No hay más mensajes en esta página.')))
                    : ListView.builder(
                        key: const Key('chat-messages'),
                        reverse: true,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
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
                                  constraints: BoxConstraints(
                                      maxWidth: limits.maxWidth >= 720
                                          ? 560
                                          : limits.maxWidth * .82),
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                      color: m.isMine
                                          ? SectionTone.chat.strongTint(context)
                                          : colors.surface,
                                      border: Border.all(
                                          color: colors.outlineVariant),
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
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (m.isMine)
                                          Text(m.authorLabel,
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.bold))
                                        else
                                          Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Flexible(
                                                    child: Text(m.authorLabel,
                                                        style: const TextStyle(
                                                            fontWeight:
                                                                FontWeight
                                                                    .bold))),
                                                ReportAction(
                                                    contentType: 'message',
                                                    contentRef: m.id,
                                                    compact: true),
                                              ]),
                                        if (m.text.isNotEmpty)
                                          SelectableText(m.text,
                                              style: widget.elder
                                                  ? const TextStyle(
                                                      fontSize: 20)
                                                  : null),
                                        if (widget.elder &&
                                            !m.isMine &&
                                            m.text.isNotEmpty)
                                          MessageReadControls(
                                              reader: _reader,
                                              id: m.id,
                                              text: m.text),
                                        if (m.attachmentKind != null)
                                          if (!m.canViewAttachment ||
                                              kIsWeb ||
                                              _chat.error != null)
                                            const Text(
                                                'Adjunto no disponible en esta vista.')
                                          else if (m.attachmentKind ==
                                                  'audio' &&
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
                                                      patientId:
                                                          widget.patientId,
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
                                              key: Key(
                                                  'chat-attachment-${m.id}'),
                                              icon: Icon(
                                                  m.attachmentKind == 'audio'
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
                                                            _activeVoice =
                                                                m.id);
                                                      } else {
                                                        setState(() =>
                                                            _activeVoice =
                                                                null);
                                                        showDialog<void>(
                                                          context: context,
                                                          builder: (_) =>
                                                              ChatAttachmentDialog(
                                                            patientId: widget
                                                                .patientId,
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
                        : _composer(limits.maxHeight * .5),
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

  Widget _composer(double availableHeight) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final target = widget.elder ? 56.0 : 48.0;
    final iconSize = widget.elder ? 28.0 : 24.0;
    final fontSize = widget.elder ? 20.0 : 16.0;
    const lineHeight = 1.15;
    final lineSize =
        MediaQuery.textScalerOf(context).scale(fontSize) * lineHeight;
    final fieldPadding = ((target - lineSize) / 2).clamp(8.0, target / 2);
    const composerPadding = EdgeInsets.fromLTRB(8, 6, 8, 6);
    final expandedText = lineSize > fontSize * lineHeight * 1.25;
    final fourLineHeight =
        4 * lineSize + 2 * fieldPadding + composerPadding.vertical;
    final maxLines = expandedText && fourLineHeight > availableHeight ? 2 : 4;
    final iconStyle = IconButton.styleFrom(
      minimumSize: Size.square(target),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.padded,
    );
    final limit = 2000 - (_template?.length ?? 0);
    return DecoratedBox(
        decoration: BoxDecoration(
          color: SectionTone.chat.tint(context),
          border: Border(top: BorderSide(color: colors.outlineVariant)),
        ),
        child: SafeArea(
            top: false,
            child: Padding(
                padding: composerPadding,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_template != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                          child: Text(
                              _template!.trim().replaceFirst(RegExp(r':$'), ''),
                              style: theme.textTheme.labelLarge),
                        ),
                      Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            if (!kIsWeb && widget.allowPhoto)
                              IconButton(
                                key: const Key('chat-photo'),
                                style: iconStyle,
                                iconSize: iconSize,
                                tooltip: hasCircleRecovery(
                                        ref, widget.patientId, 'chat')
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
                                style: iconStyle,
                                iconSize: iconSize,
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
                              child: Semantics(
                                label: 'Mensaje al círculo',
                                child: TextField(
                                  key: const Key('chat-draft'),
                                  controller: _draft,
                                  maxLength: limit,
                                  minLines: 1,
                                  maxLines: maxLines,
                                  keyboardType: TextInputType.multiline,
                                  textInputAction: TextInputAction.newline,
                                  readOnly:
                                      _chat.sending || _chat.hasPendingSend,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    fontSize: fontSize,
                                    height: lineHeight,
                                  ),
                                  buildCounter: (_,
                                          {required currentLength,
                                          required isFocused,
                                          required maxLength}) =>
                                      null,
                                  decoration: InputDecoration(
                                    hintText: 'Mensaje o @asistente',
                                    hintMaxLines: 1,
                                    fillColor: colors.surface,
                                    contentPadding: EdgeInsets.symmetric(
                                        horizontal: 10, vertical: fieldPadding),
                                    isDense: true,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton.filled(
                              key: const Key('chat-send'),
                              style: iconStyle,
                              iconSize: iconSize,
                              tooltip: _chat.sending
                                  ? 'Confirmando envío…'
                                  : _chat.hasPendingSend
                                      ? 'Reintentar mismo envío'
                                      : 'Enviar mensaje',
                              onPressed: _dictating ||
                                      _photoBusy ||
                                      _chat.sending ||
                                      _chat.loading
                                  ? null
                                  : _send,
                              icon: Icon(_chat.hasPendingSend
                                  ? Icons.refresh_rounded
                                  : Icons.send_rounded),
                            ),
                          ]),
                      if (widget.elder)
                        // Con el teclado abierto el botón se oculta sin destruir
                        // su estado, para no quitar espacio a los mensajes.
                        Visibility(
                          // El Scaffold consume el inset en su MediaQuery; se lee
                          // el de la vista para saber si el teclado está abierto.
                          visible: MediaQueryData.fromView(View.of(context))
                                      .viewInsets
                                      .bottom ==
                                  0 ||
                              _dictating ||
                              _dictationPending,
                          maintainState: true,
                          child: DictationControl(
                            key: ValueKey('dictation-${widget.patientId}'),
                            draft: _draft,
                            limit: limit,
                            enabled: _chat.canSend &&
                                !_chat.loading &&
                                !_chat.sending &&
                                !_chat.hasPendingSend &&
                                !_photoBusy,
                            onActive: (v) {
                              if (mounted) {
                                if (v) {
                                  _activeVoice = null;
                                  unawaited(_reader.stop());
                                }
                                setState(() => _dictating = v);
                                _draftChanged();
                              }
                            },
                            onPending: (v) {
                              if (mounted) {
                                _dictationPending = v;
                                _draftChanged();
                              }
                            },
                          ),
                        ),
                      ValueListenableBuilder<TextEditingValue>(
                        key: const Key('chat-counter'),
                        valueListenable: _draft,
                        builder: (context, value, _) {
                          final count = value.text.characters.length;
                          if (count < limit - 200) {
                            return const SizedBox.shrink();
                          }
                          return Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: Text('$count/$limit',
                                semanticsLabel: '$count de $limit caracteres',
                                style: theme.textTheme.bodySmall),
                          );
                        },
                      ),
                      if (_chat.sendError != null)
                        Semantics(
                            liveRegion: true,
                            child: Text(_chat.sendError!,
                                key: const Key('chat-send-error'))),
                      if (_photoError != null)
                        Semantics(liveRegion: true, child: Text(_photoError!)),
                      if (_chat.hasPendingSend && !_chat.sending)
                        TextButton(
                            onPressed: _discardRetry,
                            child: const Text('Descartar reintento')),
                    ]))));
  }
}
