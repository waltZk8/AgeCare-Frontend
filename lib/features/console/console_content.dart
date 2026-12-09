import '../../core/utils/install_voice.dart';
import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/core_providers.dart';
import '../auth/presentation/providers/session_provider.dart';
import '../entertainment/joke_narrator.dart';
import '../news/news_feed.dart';
import '../news/news_speaker.dart';
import 'console_flags.dart';

typedef ConsoleFeedQuery = ({String path, String? kind});

/// Lo publicado por la consola. Si el servidor no lo ofrece o falla, la sección
/// simplemente no aparece: nunca bloquea la pantalla que la contiene.
final consoleFeedProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, ConsoleFeedQuery>((ref, query) async {
  final account =
      ref.watch(sessionProvider.select((value) => value.valueOrNull?.id));
  if (account == null || !consoleScreensEnabled) return const [];
  final cancel = CancelToken();
  ref.onDispose(cancel.cancel);
  try {
    final response = await ref.watch(apiClientProvider).dio.get<Object?>(
          '/console-feed/${query.path}',
          queryParameters: {if (query.kind != null) 'kind': query.kind},
          cancelToken: cancel,
        );
    final data = response.data;
    if (data is! List) return const [];
    return [
      for (final item in data.whereType<Map>()) Map<String, dynamic>.from(item)
    ];
  } catch (_) {
    return const [];
  }
});

/// Dirección HTTPS publicada por la consola, o null si no es segura.
Uri? consoleLink(Object? value) {
  final uri = value is String ? Uri.tryParse(value) : null;
  return uri != null && isNewsUrl(uri) ? uri : null;
}

abstract interface class ConsoleAudio {
  /// Falso si el audio no pudo empezar; entonces se lee el texto.
  Future<bool> play(Uri uri);
  Future<void> stop();
}

class DeviceConsoleAudio implements ConsoleAudio {
  AudioPlayer? _player;

  @override
  Future<bool> play(Uri uri) async {
    try {
      final player = _player ??= AudioPlayer();
      await player.stop();
      await player
          .play(UrlSource(uri.toString()))
          .timeout(const Duration(seconds: 8));
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _player?.stop();
    } catch (_) {
      // El reproductor puede haberse cerrado.
    }
  }

  Future<void> dispose() async {
    try {
      await _player?.dispose();
    } catch (_) {
      // Nada que liberar.
    }
  }
}

final consoleAudioProvider = Provider.autoDispose<ConsoleAudio>((ref) {
  final audio = DeviceConsoleAudio();
  ref.onDispose(() => unawaited(audio.dispose()));
  return audio;
});

String _title(String kind) => kind == 'joke'
    ? 'Chistes del equipo AgeCare'
    : 'Noticias del equipo AgeCare';

/// Acceso al contenido publicado; no ocupa espacio mientras no haya nada.
class ConsoleContentButton extends ConsumerWidget {
  const ConsoleContentButton({super.key, required this.kind});
  final String kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref
            .watch(consoleFeedProvider((path: 'content', kind: kind)))
            .valueOrNull ??
        const [];
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(minimumSize: const Size(64, 56)),
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => ConsoleContentScreen(kind: kind))),
        child: Text(_title(kind), textAlign: TextAlign.center),
      ),
    );
  }
}

class ConsoleContentScreen extends ConsumerStatefulWidget {
  const ConsoleContentScreen({super.key, required this.kind});
  final String kind;

  @override
  ConsumerState<ConsoleContentScreen> createState() =>
      _ConsoleContentScreenState();
}

class _ConsoleContentScreenState extends ConsumerState<ConsoleContentScreen>
    with WidgetsBindingObserver {
  late final ConsoleAudio _audio;
  late final NewsSpeaker _speaker;
  late final JokeNarrator? _narrator;
  int _turn = 0;
  String? _playing;
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _audio = ref.read(consoleAudioProvider);
    _speaker = ref.read(newsSpeakerProvider);
    _narrator = widget.kind == 'joke' ? ref.read(jokeNarratorProvider) : null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      unawaited(_stop());
    } else if (_message != null) {
      unawaited(_checkVoice());
    }
  }

  Future<void> _checkVoice() async {
    final turn = _turn;
    try {
      final narrator = _narrator;
      if (narrator != null) await narrator.prepare();
      final ready = narrator?.status == JokeVoiceStatus.ready ||
          (narrator == null && await _speaker.initialize());
      if (mounted && ready && turn == _turn) setState(() => _message = null);
    } catch (_) {
      // The message stays visible until the device provides a Spanish voice.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _turn++;
    unawaited(_silence());
    super.dispose();
  }

  Future<void> _silence() async {
    final narrator = _narrator;
    if (narrator != null) {
      await Future.wait([_audio.stop(), narrator.stop()]);
      return;
    }
    await _audio.stop();
    try {
      await _speaker.stop();
    } catch (_) {
      // El motor de voz puede no estar disponible.
    }
  }

  Future<void> _stop() async {
    _turn++;
    if (mounted) setState(() => _playing = null);
    await _silence();
  }

  Future<void> _listen(String id, Map<String, dynamic> item) async {
    final turn = ++_turn;
    setState(() {
      _playing = id;
      _message = null;
    });
    await _silence();
    if (!mounted || turn != _turn) return;
    final link = consoleLink(item['audio_url']);
    if (link != null && await _audio.play(link)) return;
    if (!mounted || turn != _turn) return;
    try {
      final narrator = _narrator;
      if (narrator != null) {
        await narrator.prepare();
        if (!mounted || turn != _turn) return;
        final completed = await narrator.tellPublished(
            '${item['title'] ?? ''}', '${item['body'] ?? ''}');
        if (!mounted || turn != _turn) return;
        if (!completed) throw StateError('sin voz');
        setState(() => _playing = null);
        return;
      }
      if (!await _speaker.initialize()) throw StateError('sin voz');
      if (!mounted || turn != _turn) return;
      await _speaker.speak('${item['title']}. ${item['body']}');
    } catch (_) {
      if (mounted && turn == _turn) {
        setState(() {
          _playing = null;
          _message =
              'La voz en español no está disponible en este dispositivo.';
        });
        unawaited(showInstallVoice(context));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(consoleAudioProvider);
    ref.watch(newsSpeakerProvider);
    if (_narrator != null) {
      ref.listen(sessionProvider.select((s) => s.valueOrNull?.id),
          (before, after) {
        if (before != after) unawaited(_stop());
      });
    }
    final query = (path: 'content', kind: widget.kind);
    final feed = ref.watch(consoleFeedProvider(query));
    final items = feed.valueOrNull ?? const [];
    return Scaffold(
      appBar: AppBar(title: Text(_title(widget.kind))),
      body: feed.isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (_message != null)
                Semantics(liveRegion: true, child: Text(_message!)),
              if (items.isEmpty) const Text('No hay publicaciones por ahora.'),
              for (final item in items)
                _card(context, '${item['content_id'] ?? item['id']}', item),
            ]),
    );
  }

  Widget _card(BuildContext context, String id, Map<String, dynamic> item) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${item['title'] ?? ''}', style: text.titleLarge),
          const SizedBox(height: 8),
          Text('${item['body'] ?? ''}', style: text.bodyLarge),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton(
              key: Key('console-listen-$id'),
              onPressed: () => unawaited(_listen(id, item)),
              child: const Text('Escuchar'),
            ),
            if (_playing == id)
              TextButton(
                  onPressed: () => unawaited(_stop()),
                  child: const Text('Detener')),
          ]),
        ]),
      ),
    );
  }
}
