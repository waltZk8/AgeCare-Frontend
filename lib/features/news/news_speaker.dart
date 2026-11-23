import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';

abstract interface class NewsSpeaker {
  Future<bool> initialize();
  Future<void> speak(String text);
  Future<void> pause();
  Future<void> stop();
}

enum NewsSpeechResult { completed, interrupted, failed }

/// A separate result lets the command queue accept Pause or Stop during speech.
abstract interface class NewsSpeechCompletion {
  Future<NewsSpeechResult>? get speechResult;
}

class DeviceNewsSpeaker implements NewsSpeaker, NewsSpeechCompletion {
  final FlutterTts _tts = FlutterTts();
  Completer<NewsSpeechResult>? _speech;
  bool _started = false;

  @override
  Future<NewsSpeechResult>? get speechResult => _speech?.future;

  @override
  Future<bool> initialize() async {
    _tts.setStartHandler(() => _started = true);
    _tts.setContinueHandler(() => _started = true);
    _tts.setCompletionHandler(() {
      if (_started) _finish(NewsSpeechResult.completed);
    });
    _tts.setCancelHandler(() {
      if (_started) _finish(NewsSpeechResult.interrupted);
    });
    _tts.setErrorHandler((_) => _finish(NewsSpeechResult.failed));
    final available = await _tts.isLanguageAvailable('es');
    if (available != true && available != 1) return false;
    return await _tts.setLanguage('es') == 1;
  }

  void _finish(NewsSpeechResult result) {
    _started = false;
    final speech = _speech;
    if (speech != null && !speech.isCompleted) speech.complete(result);
  }

  @override
  Future<void> speak(String text) async {
    _finish(NewsSpeechResult.interrupted);
    _speech = Completer<NewsSpeechResult>();
    if (await _tts.speak(text) != 1) {
      _finish(NewsSpeechResult.failed);
      throw StateError('TTS unavailable');
    }
  }

  @override
  Future<void> pause() async {
    _finish(NewsSpeechResult.interrupted);
    if (await _tts.pause() != 1) throw StateError('TTS could not pause');
  }

  @override
  Future<void> stop() async {
    _finish(NewsSpeechResult.interrupted);
    if (await _tts.stop() != 1) throw StateError('TTS could not stop');
  }
}

final newsSpeakerProvider = Provider.autoDispose<NewsSpeaker>((ref) {
  // flutter_tts has one platform channel. Reuse its adapter across tab visits.
  ref.keepAlive();
  return DeviceNewsSpeaker();
});
