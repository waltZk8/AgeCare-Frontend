import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/utils/request_id.dart';
import '../../auth/presentation/providers/session_provider.dart';
import '../data/chat_media_repository.dart';
import '../data/chat_repository.dart';

class _PrivatePlayback {
  AudioPlayer? _player;
  File? _file;
  Directory? _directory;
  bool _closed = false;
  bool _preparing = false;
  int _playRequest = 0;

  Future<void> play(Uint8List bytes, {required bool wav}) async {
    if (_closed || _preparing) return;
    _preparing = true;
    final request = ++_playRequest;
    try {
      final player = _player ??= AudioPlayer();
      final existing = _file;
      if (existing == null) {
        final cache = await getTemporaryDirectory();
        if (_closed) return;
        final dir = await cache.createTemp('agecare-chat-');
        if (_closed) {
          await dir.delete();
          return;
        }
        _directory = dir;
        final file = _file = File(
            '${dir.path}${Platform.pathSeparator}voice.${wav ? 'wav' : 'mp3'}');
        await file.writeAsBytes(bytes, flush: true);
      }
      if (!_closed && request == _playRequest) {
        await player.stop();
        if (!_closed && request == _playRequest) {
          await player.play(DeviceFileSource(
            _file!.path,
            mimeType: wav ? 'audio/wav' : 'audio/mpeg',
          ));
        }
      }
    } finally {
      _preparing = false;
    }
  }

  Future<void> stop() async {
    _playRequest++;
    await _player?.stop();
  }

  Future<void> dispose() async {
    _closed = true;
    try {
      await _player?.dispose();
    } finally {
      final file = _file;
      final directory = _directory;
      if (file != null && await file.exists()) await file.delete();
      if (directory != null && await directory.exists()) {
        await directory.delete();
      }
    }
  }
}

class InlineVoiceComposer extends ConsumerStatefulWidget {
  final String patientId;
  final VoidCallback onClose;
  final VoidCallback onSent;
  const InlineVoiceComposer({
    super.key,
    required this.patientId,
    required this.onClose,
    required this.onSent,
  });

  @override
  ConsumerState<InlineVoiceComposer> createState() => _VoiceDraftState();
}

class _VoiceDraftState extends ConsumerState<InlineVoiceComposer>
    with WidgetsBindingObserver {
  final _recorder = AudioRecorder();
  final _cancel = CancelToken();
  final _clientId = newRequestId();
  final _pcm = BytesBuilder(copy: false);
  final _playback = _PrivatePlayback();
  StreamSubscription<Uint8List>? _subscription;
  Timer? _limit;
  Uint8List? _wav;
  bool _recording = false;
  bool _busy = false;
  bool _revoked = false;
  String? _message;
  late final String? _userId;

  @override
  void initState() {
    super.initState();
    _userId = ref.read(sessionProvider).valueOrNull?.id;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_start());
    });
  }

  Future<void> _start() async {
    if (_busy || _recording || _revoked) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (!await _recorder.hasPermission()) {
        if (mounted) {
          _message = 'Permite el micrófono en los ajustes para grabar.';
        }
        return;
      }
      if (!mounted || _revoked) return;
      final stream = await _recorder.startStream(const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: voiceSampleRate,
        numChannels: 1,
        autoGain: true,
        noiseSuppress: true,
      ));
      if (!mounted || _revoked) return;
      _recording = true;
      _subscription = stream.listen((chunk) {
        final remaining = maxVoiceBytes - _pcm.length;
        if (remaining > 0) {
          _pcm.add(
              chunk.length <= remaining ? chunk : chunk.sublist(0, remaining));
        }
        if (_pcm.length >= maxVoiceBytes && !_busy) unawaited(_stop());
      }, onError: (Object _) {
        if (mounted && !_busy) unawaited(_stop());
      });
      _limit = Timer(const Duration(seconds: 58), () => unawaited(_stop()));
    } catch (_) {
      if (mounted) _message = 'No pudimos iniciar la grabación.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    if (!_recording || _busy) return;
    setState(() => _busy = true);
    _limit?.cancel();
    try {
      await _recorder.stop();
      await _subscription?.cancel();
      if (mounted && !_revoked) {
        _wav = encodeVoiceWav(_pcm.takeBytes());
      }
    } catch (_) {
      _pcm.clear();
      if (mounted) {
        _message = 'La grabación quedó incompleta. Intenta de nuevo.';
      }
    } finally {
      if (mounted) {
        setState(() {
          _recording = false;
          _busy = false;
        });
      }
    }
  }

  Future<void> _send() async {
    final wav = _wav;
    if (wav == null ||
        _busy ||
        _revoked ||
        _userId == null ||
        ref.read(sessionProvider).valueOrNull?.id != _userId) {
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await _playback.stop();
      await ref.read(chatMediaRepositoryProvider).sendVoice(
            widget.patientId,
            _clientId,
            wav,
            _cancel,
          );
      if (mounted && !_revoked) widget.onSent();
    } catch (error) {
      if (!mounted || _revoked) return;
      if (error is ApiException &&
          const [401, 403, 404].contains(error.statusCode)) {
        _wav = null;
        _revoked = true;
      }
      setState(() {
        _busy = false;
        _message = error is ApiException
            ? error.message
            : 'No pudimos confirmar el envío. Reintenta la misma grabación.';
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (_recording) unawaited(_stop());
      unawaited(_playback.stop().catchError((Object _) {}));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _limit?.cancel();
    _cancel.cancel();
    _pcm.clear();
    unawaited(_subscription?.cancel());
    unawaited(_recorder.dispose().catchError((Object _) {}));
    unawaited(_playback.dispose().catchError((Object _) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider.select((state) => state.valueOrNull?.id),
        (_, next) {
      if (next == _userId) return;
      _revoked = true;
      _cancel.cancel();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onClose();
      });
    });
    final wav = _wav;
    return Card(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Nota de voz', style: Theme.of(context).textTheme.titleMedium),
            Text(_recording
                ? 'Grabando. Pulsa Detener al terminar.'
                : wav == null
                    ? 'Puedes grabar hasta 58 segundos.'
                    : 'La nota se compartirá cuando pulses Enviar.'),
            if (_message != null)
              Semantics(liveRegion: true, child: Text(_message!)),
            const SizedBox(height: 12),
            if (wav == null && !_revoked)
              FilledButton.icon(
                onPressed: _busy
                    ? null
                    : _recording
                        ? _stop
                        : _start,
                icon: Icon(_recording ? Icons.stop : Icons.mic_none),
                label: Text(_recording ? 'Detener' : 'Grabar'),
              ),
            if (wav != null)
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        try {
                          await _playback.play(wav, wav: true);
                        } catch (_) {
                          if (mounted) {
                            setState(() => _message =
                                'No pudimos reproducir la grabación.');
                          }
                        }
                      },
                icon: const Icon(Icons.play_arrow),
                label: const Text('Escuchar'),
              ),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                TextButton(
                  onPressed: _busy ? null : widget.onClose,
                  child: const Text('Descartar'),
                ),
                if (wav != null) ...[
                  TextButton(
                    onPressed: _busy ? null : _playback.stop,
                    child: const Text('Detener audio'),
                  ),
                  FilledButton(
                    onPressed: _busy ? null : _send,
                    child: const Text('Enviar nota'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class ChatAttachmentDialog extends ConsumerStatefulWidget {
  final String patientId;
  final ChatMessage message;
  final VoidCallback? onClose;
  final bool photoPreview;
  const ChatAttachmentDialog(
      {super.key,
      required this.patientId,
      required this.message,
      this.onClose,
      this.photoPreview = false});

  @override
  ConsumerState<ChatAttachmentDialog> createState() => _ChatAttachmentState();
}

class _ChatAttachmentState extends ConsumerState<ChatAttachmentDialog>
    with WidgetsBindingObserver {
  final _cancel = CancelToken();
  final _playback = _PrivatePlayback();
  late final Future<Uint8List> _content;
  late final String? _userId;
  MemoryImage? _image;
  bool _audioError = false;
  bool _starting = false;
  bool get _audio => widget.message.attachmentKind == 'audio';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _userId = ref.read(sessionProvider).valueOrNull?.id;
    _content = ref.read(chatMediaRepositoryProvider).load(
          widget.patientId,
          widget.message.id,
          _audio ? 'audio/mpeg' : 'image/jpeg',
          _cancel,
        );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancel.cancel();
    final image = _image;
    if (image != null) unawaited(image.evict());
    unawaited(_playback.dispose().catchError((Object _) {}));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_playback.stop().catchError((Object _) {}));
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUser =
        ref.watch(sessionProvider.select((state) => state.valueOrNull?.id));
    ref.listen(sessionProvider.select((state) => state.valueOrNull?.id),
        (_, next) {
      if (next == _userId) return;
      _cancel.cancel();
      if (widget.photoPreview) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          final close = widget.onClose;
          if (close != null) {
            close();
          } else {
            Navigator.pop(context);
          }
        }
      });
    });
    if (currentUser != _userId) return const SizedBox.shrink();
    final content = FutureBuilder<Uint8List>(
      future: _content,
      builder: (_, snapshot) {
        if (snapshot.hasError) {
          return const Text(
              'No se pudo abrir el adjunto. Revisa tu acceso y conexión.');
        }
        final bytes = snapshot.data;
        if (bytes == null) {
          const progress =
              SizedBox(width: 160, child: LinearProgressIndicator());
          return widget.photoPreview
              ? const Center(widthFactor: 1, heightFactor: 1, child: progress)
              : progress;
        }
        if (!_audio) {
          return Image(
              image: _image ??= MemoryImage(bytes),
              fit: BoxFit.contain,
              semanticLabel: 'Foto adjunta del círculo',
              errorBuilder: (_, __, ___) =>
                  const Text('No se pudo mostrar la foto.'));
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_audioError) const Text('No se pudo reproducir el audio.'),
            OutlinedButton.icon(
              icon: const Icon(Icons.play_arrow),
              label: const Text('Escuchar'),
              onPressed: _starting
                  ? null
                  : () async {
                      setState(() {
                        _audioError = false;
                        _starting = true;
                      });
                      try {
                        await _playback.play(bytes, wav: false);
                      } catch (_) {
                        if (mounted) setState(() => _audioError = true);
                      } finally {
                        if (mounted) setState(() => _starting = false);
                      }
                    },
            ),
            TextButton(onPressed: _playback.stop, child: const Text('Detener')),
          ],
        );
      },
    );
    if (widget.photoPreview) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
              minWidth: 160, minHeight: 120, maxWidth: 280, maxHeight: 220),
          child: content,
        ),
      );
    }
    final close = widget.onClose;
    if (close != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          content,
          TextButton(onPressed: close, child: const Text('Cerrar audio')),
        ],
      );
    }
    return AlertDialog(
      scrollable: true,
      title: const Text('Foto del círculo'),
      content: content,
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar'))
      ],
    );
  }
}
