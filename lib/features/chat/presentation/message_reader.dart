import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../news/news_speaker.dart';

final messageSpeakerFactoryProvider = Provider<NewsSpeaker Function()>(
    (_) => () => DeviceNewsSpeaker(localOnly: true));

class MessageReader extends ChangeNotifier {
  MessageReader(this.voice);
  final NewsSpeaker voice;
  String? active, error;
  bool busy = false, paused = false, _closed = false;
  int _epoch = 0;
  bool _used = false;
  void _changed() {
    if (!_closed) notifyListeners();
  }

  Future<void> listen(String id, String text) async {
    if (busy) return;
    _used = true;
    final epoch = ++_epoch;
    busy = true;
    error = null;
    _changed();
    try {
      await voice.stop().timeout(const Duration(seconds: 2));
      if (!await voice.initialize().timeout(const Duration(seconds: 5))) {
        throw StateError('No local voice');
      }
      if (_closed || epoch != _epoch) return;
      active = id;
      paused = false;
      await voice.speak(text).timeout(const Duration(seconds: 5));
      if (voice case final NewsSpeechCompletion completion) {
        unawaited(completion.speechResult?.then((_) {
              if (!_closed && epoch == _epoch) {
                active = null;
                _changed();
              }
            }) ??
            Future<void>.value());
      }
    } catch (_) {
      if (!_closed && epoch == _epoch) {
        active = null;
        error =
            'No pudimos leer el mensaje. Revisa la voz española sin conexión del teléfono.';
      }
    } finally {
      if (!_closed && epoch == _epoch) {
        busy = false;
        _changed();
      }
    }
  }

  Future<void> pause() async {
    try {
      await voice.pause().timeout(const Duration(seconds: 2));
      if (!_closed) {
        paused = true;
        _changed();
      }
    } catch (_) {
      await stop();
    }
  }

  Future<void> stop() async {
    ++_epoch;
    active = null;
    paused = false;
    busy = false;
    _changed();
    if (!_used) return;
    try {
      await voice.stop().timeout(const Duration(seconds: 2));
    } catch (_) {/* Keep navigation available. */}
  }

  @override
  void dispose() {
    _closed = true;
    unawaited(stop());
    super.dispose();
  }
}

class MessageReadControls extends StatelessWidget {
  const MessageReadControls(
      {super.key, required this.reader, required this.id, required this.text});
  final MessageReader reader;
  final String id, text;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: reader,
        builder: (_, __) => Wrap(children: [
          if (reader.error != null)
            Text(reader.error!, semanticsLabel: reader.error),
          if (reader.active != id || reader.paused)
            TextButton.icon(
                onPressed: reader.busy ? null : () => reader.listen(id, text),
                icon: const Icon(Icons.volume_up),
                label: Text(reader.paused && reader.active == id
                    ? 'Escuchar de nuevo'
                    : 'Escuchar mensaje'))
          else
            TextButton.icon(
                onPressed: reader.pause,
                icon: const Icon(Icons.pause),
                label: const Text('Pausar lectura')),
          if (reader.active == id)
            TextButton.icon(
                onPressed: reader.stop,
                icon: const Icon(Icons.stop),
                label: const Text('Detener lectura')),
        ]),
      );
}
