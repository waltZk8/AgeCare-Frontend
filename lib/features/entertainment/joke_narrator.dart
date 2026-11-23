import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../news/news_speaker.dart';
import 'jokes_bank.dart';

enum JokeDelivery { setup, punchline, question }

enum JokeVoiceStatus { checking, ready, unavailable }

class JokeSpeech {
  const JokeSpeech(this.completed);
  final Future<bool> completed;
}

abstract interface class JokeVoice {
  Future<bool> prepare();
  Future<JokeSpeech> start(String text, JokeDelivery delivery);
  Future<void> finish({required bool interrupt});
}

const _spanishLocales = ['es-MX', 'es-US', 'es-419', 'es-CL', 'es-ES'];

String _locale(Object? value) =>
    value is String ? value.replaceAll('_', '-').toLowerCase() : '';

List<Map<String, String>> rankedSpanishVoices(Object? value) {
  if (value is! List) return [];
  int localeRank(Map<String, String> voice) {
    final locale = _locale(voice['locale']);
    final index = _spanishLocales.indexWhere((item) => _locale(item) == locale);
    return index == -1 ? _spanishLocales.length : index;
  }

  int quality(Map<String, String> voice) {
    final details = '${voice['quality']} ${voice['name']}'.toLowerCase();
    final premium = const [
      'neural',
      'premium',
      'enhanced',
      'very_high',
      'very high',
      'high'
    ].any(details.contains);
    final network =
        voice['network_required'] == '1' || voice['network_required'] == 'true';
    return (premium ? 2 : 0) + (network ? 1 : 0);
  }

  final voices = value
      .whereType<Map>()
      .map((entry) => {
            for (final item in entry.entries)
              if (item.key is String &&
                  (item.value is String ||
                      item.value is num ||
                      item.value is bool))
                item.key as String: item.value.toString(),
          })
      .where((entry) {
    final locale = _locale(entry['locale']);
    return (locale == 'es' || locale.startsWith('es-')) &&
        (entry['name']?.isNotEmpty ?? false);
  }).toList();
  voices.sort((a, b) {
    final byLocale = localeRank(a).compareTo(localeRank(b));
    return byLocale != 0 ? byLocale : quality(b).compareTo(quality(a));
  });
  return voices;
}

class _DeviceJokeVoice implements JokeVoice {
  _DeviceJokeVoice(this._speaker);

  // Inbound callbacks stay owned by the shared flutter_tts adapter.
  static const _channel = MethodChannel('flutter_tts');
  final NewsSpeaker _speaker;
  Map<String, String>? _voice;
  String? _language;
  double _normalRate = .5;
  bool _configured = false;

  Future<bool> _applyVoice(Map<String, String> voice) async {
    final result = await _channel.invokeMethod<Object>('setVoice', {
      'name': voice['name'],
      'locale': voice['locale'],
      if (voice['identifier'] case final identifier?) 'identifier': identifier,
    });
    return result == 1 || result == true;
  }

  Future<bool> _applyLanguage(String language) async {
    final result = await _channel.invokeMethod<Object>('setLanguage', language);
    return result == 1 || result == true;
  }

  @override
  Future<bool> prepare() async {
    final generic = await _speaker.initialize();
    _voice = null;
    _language = null;
    try {
      final range = await _channel
          .invokeMapMethod<String, Object?>('getSpeechRateValidRange');
      final normal = double.tryParse('${range?['normal']}');
      if (normal != null && normal.isFinite) _normalRate = normal;
    } on PlatformException {
      // Some engines expose a smaller API.
    } on MissingPluginException {
      // Use the shared adapter's default range.
    }

    try {
      final voices =
          rankedSpanishVoices(await _channel.invokeMethod<Object>('getVoices'));
      for (final voice in voices) {
        if (await _applyVoice(voice)) {
          _voice = voice;
          await _applyLanguage('es');
          return true;
        }
      }
    } on PlatformException {
      // Fall back to locale selection.
    } on MissingPluginException {
      // Fall back to locale selection.
    }

    for (final locale in [..._spanishLocales, 'es']) {
      final available = locale == 'es' && generic
          ? true
          : await _channel.invokeMethod<Object>('isLanguageAvailable', locale);
      if ((available == true || available == 1) &&
          await _applyLanguage(locale)) {
        _language = locale;
        await _applyLanguage('es');
        return true;
      }
    }
    return false;
  }

  @override
  Future<JokeSpeech> start(String text, JokeDelivery delivery) async {
    _configured = true;
    final voice = _voice;
    final ready = voice == null
        ? await _applyLanguage(_language ?? 'es')
        : await _applyVoice(voice);
    if (!ready) throw StateError('Spanish voice unavailable');
    final punchline = delivery == JokeDelivery.punchline;
    final rate = (_normalRate * (punchline ? 1.04 : .86)).clamp(.2, .75);
    await _channel.invokeMethod<Object>('setPitch', punchline ? 1.12 : 1.04);
    await _channel.invokeMethod<Object>('setSpeechRate', rate);
    await _speaker.speak(text);
    final source = _speaker;
    final result = source is NewsSpeechCompletion
        ? (source as NewsSpeechCompletion).speechResult
        : null;
    if (result == null) throw StateError('Voice completion unavailable');
    return JokeSpeech(
        result.then((event) => event == NewsSpeechResult.completed));
  }

  @override
  Future<void> finish({required bool interrupt}) async {
    if (!_configured) return;
    _configured = false;
    try {
      if (interrupt) await _speaker.stop();
    } finally {
      await _channel.invokeMethod<Object>('setSpeechRate', _normalRate);
      await _channel.invokeMethod<Object>('setPitch', 1.0);
      await _applyLanguage('es');
    }
  }
}

final jokeVoiceProvider = Provider.autoDispose<JokeVoice>((ref) {
  ref.keepAlive();
  return _DeviceJokeVoice(ref.watch(newsSpeakerProvider));
});

final jokeNarratorProvider = Provider.autoDispose<JokeNarrator>((ref) {
  ref.keepAlive();
  final narrator = JokeNarrator(ref.watch(jokeVoiceProvider));
  ref.onDispose(narrator.dispose);
  return narrator;
});

class JokeNarrator extends ChangeNotifier {
  JokeNarrator(this._voice,
      {Future<void> Function(Duration) pause = Future<void>.delayed})
      : _pause = pause;

  static const theatricalPause = Duration(milliseconds: 800);
  final JokeVoice _voice;
  final Future<void> Function(Duration) _pause;
  Future<void> _tail = Future.value();
  Completer<void>? _cancel;
  int _generation = 0;
  bool _disposed = false;
  bool playing = false;
  JokeVoiceStatus status = JokeVoiceStatus.checking;

  Future<T> _enqueue<T>(Future<T> Function() command) {
    final pending = _tail.then((_) => command());
    _tail = pending.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return pending;
  }

  bool _current(int generation) => !_disposed && generation == _generation;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> prepare() async {
    final generation = _generation;
    status = JokeVoiceStatus.checking;
    _changed();
    try {
      final ready = await _enqueue(
          () async => _current(generation) && await _voice.prepare());
      if (_current(generation)) {
        status = ready ? JokeVoiceStatus.ready : JokeVoiceStatus.unavailable;
      }
    } catch (_) {
      if (_current(generation)) status = JokeVoiceStatus.unavailable;
    }
    if (_current(generation)) _changed();
  }

  Future<bool> tell(Joke joke, {required VoidCallback reveal}) =>
      _play(joke.setup, JokeDelivery.setup,
          punchline: joke.punchline, reveal: reveal);

  Future<bool> readQuestion(String question) =>
      _play(question, JokeDelivery.question);

  Future<bool> _speak(String text, JokeDelivery delivery, int generation,
      Future<void> cancelled) async {
    final speech = await _enqueue(() async {
      if (!_current(generation)) return null;
      return _voice.start(text, delivery);
    });
    if (speech == null || !_current(generation)) return false;
    final deadline = Completer<bool>();
    final timer =
        Timer(const Duration(seconds: 40), () => deadline.complete(false));
    try {
      return await Future.any(
          [speech.completed, cancelled.then((_) => false), deadline.future]);
    } finally {
      timer.cancel();
    }
  }

  Future<bool> _play(String text, JokeDelivery delivery,
      {String? punchline, VoidCallback? reveal}) async {
    if (status != JokeVoiceStatus.ready || playing || _disposed) return false;
    final cancellation = Completer<void>();
    _cancel = cancellation;
    final generation = ++_generation;
    playing = true;
    _changed();
    var completed = false;
    try {
      if (!await _speak(text, delivery, generation, cancellation.future)) {
        if (_current(generation)) throw StateError('Narration interrupted');
        return false;
      }
      if (punchline != null) {
        await Future.any([_pause(theatricalPause), cancellation.future]);
        if (!_current(generation)) return false;
        reveal?.call();
        if (!await _speak(punchline, JokeDelivery.punchline, generation,
            cancellation.future)) {
          if (_current(generation)) throw StateError('Narration interrupted');
          return false;
        }
      }
      completed = _current(generation);
      return completed;
    } catch (_) {
      if (_current(generation)) {
        status = JokeVoiceStatus.unavailable;
        reveal?.call();
      }
      return false;
    } finally {
      if (_current(generation)) {
        await _finish(interrupt: !completed);
        if (_current(generation)) {
          playing = false;
          _cancel = null;
          _changed();
        }
      }
    }
  }

  Future<void> _finish({required bool interrupt}) async {
    try {
      await _enqueue(() => _voice.finish(interrupt: interrupt));
    } catch (_) {
      if (!_disposed) {
        status = JokeVoiceStatus.unavailable;
        _changed();
      }
    }
  }

  Future<void> stop() {
    _generation++;
    final cancellation = _cancel;
    if (cancellation != null && !cancellation.isCompleted) {
      cancellation.complete();
    }
    _cancel = null;
    playing = false;
    _changed();
    return _finish(interrupt: true);
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(stop());
    super.dispose();
  }
}
