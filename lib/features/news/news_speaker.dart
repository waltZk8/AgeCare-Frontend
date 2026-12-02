import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';

const _spanishLocales = ['es-mx', 'es-us', 'es-419', 'es-cl', 'es-es'];

/// Ritmo algo más lento que el del motor para una escucha cómoda.
const _newsSpeechRate = .45;

String _localeTag(Object? value) =>
    value is String ? value.replaceAll('_', '-').toLowerCase() : '';

/// Ordena las voces españolas instaladas: primero las variantes más cercanas al
/// español de Chile y, dentro de cada variante, la de mejor calidad o en red.
/// Una voz neural suena bastante más natural que la predeterminada del sistema.
List<Map<String, String>> rankedSpanishVoices(Object? value) {
  if (value is! List) return [];
  final voices = <Map<String, String>>[];
  for (final entry in value.whereType<Map>()) {
    final voice = {
      for (final item in entry.entries)
        if (item.key is String &&
            (item.value is String || item.value is num || item.value is bool))
          item.key as String: item.value.toString(),
    };
    final locale = _localeTag(voice['locale']);
    if ((locale == 'es' || locale.startsWith('es-')) &&
        (voice['name']?.trim().isNotEmpty ?? false)) {
      voices.add(voice);
    }
  }

  int localeRank(Map<String, String> voice) {
    final index = _spanishLocales.indexOf(_localeTag(voice['locale']));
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
      'high',
    ].any(details.contains);
    final network =
        voice['network_required'] == '1' || voice['network_required'] == 'true';
    return (premium ? 2 : 0) + (network ? 1 : 0);
  }

  voices.sort((a, b) {
    final byLocale = localeRank(a).compareTo(localeRank(b));
    return byLocale != 0 ? byLocale : quality(b).compareTo(quality(a));
  });
  return voices;
}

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

/// Permite que otra función (los chistes) fije ritmo y tono mientras reutiliza
/// este adaptador, sin que la lectura de noticias los sobrescriba.
abstract interface class SpeechProsodyOwner {
  set externalProsody(bool value);
}

class DeviceNewsSpeaker
    implements NewsSpeaker, NewsSpeechCompletion, SpeechProsodyOwner {
  DeviceNewsSpeaker({this.localOnly = false});
  final bool localOnly;
  final FlutterTts _tts = FlutterTts();
  Completer<NewsSpeechResult>? _speech;
  bool _started = false;
  bool _ready = false;
  bool _external = false;

  @override
  Future<NewsSpeechResult>? get speechResult => _speech?.future;

  @override
  set externalProsody(bool value) => _external = value;

  @override
  Future<bool> initialize() async {
    if (_ready) return true;
    _tts.setStartHandler(() => _started = true);
    _tts.setContinueHandler(() => _started = true);
    _tts.setCompletionHandler(() {
      if (_started) _finish(NewsSpeechResult.completed);
    });
    _tts.setCancelHandler(() {
      if (_started) _finish(NewsSpeechResult.interrupted);
    });
    _tts.setErrorHandler((_) => _finish(NewsSpeechResult.failed));
    try {
      for (final voice in rankedSpanishVoices(await _tts.getVoices)) {
        if (localOnly && !['0', 'false'].contains(voice['network_required'])) {
          continue;
        }
        try {
          if (await _tts.setVoice({
                'name': voice['name']!,
                'locale': voice['locale']!,
                if (voice['identifier'] case final identifier?)
                  'identifier': identifier,
              }) ==
              1) {
            return _ready = true;
          }
        } catch (_) {
          // Probar la siguiente voz instalada.
        }
      }
    } catch (_) {
      // Un motor sin catálogo de voces todavía puede fijar el idioma.
    }
    if (localOnly) return false;
    for (final language in ['es', ..._spanishLocales]) {
      try {
        final available = await _tts.isLanguageAvailable(language);
        if ((available == true || available == 1) &&
            await _tts.setLanguage(language) == 1) {
          return _ready = true;
        }
      } catch (_) {
        // Probar la siguiente variante del español.
      }
    }
    return false;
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
    if (!_external) {
      for (final setting in <Future<dynamic> Function()>[
        () => _tts.setSpeechRate(_newsSpeechRate),
        () => _tts.setPitch(1.0),
      ]) {
        try {
          await setting();
        } catch (_) {
          // Conservar el valor nativo si el motor no acepta el ajuste.
        }
      }
    }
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
