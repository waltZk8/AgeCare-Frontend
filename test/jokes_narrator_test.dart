import 'dart:async';

import 'package:agecare_app/features/entertainment/joke_narrator.dart';
import 'package:agecare_app/features/entertainment/jokes_bank.dart';
import 'package:agecare_app/features/news/news_speaker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _ControlledVoice implements JokeVoice {
  _ControlledVoice({this.available = true});
  final bool available;
  final started = <(String, JokeDelivery)>[];
  final completions = <Completer<bool>>[];
  final finished = <bool>[];

  @override
  Future<bool> prepare() async => available;

  @override
  Future<JokeSpeech> start(String text, JokeDelivery delivery) async {
    started.add((text, delivery));
    final result = Completer<bool>();
    completions.add(result);
    return JokeSpeech(result.future);
  }

  @override
  Future<void> finish({required bool interrupt}) async {
    finished.add(interrupt);
    if (interrupt) {
      for (final completion in completions.where((item) => !item.isCompleted)) {
        completion.complete(false);
      }
    }
  }
}

Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reutiliza el canal de voz y restaura ritmo y tono para Alegrías',
      () async {
    const channel = MethodChannel('flutter_tts');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'getVoices' => [
            {
              'name': 'Voz ficticia',
              'locale': 'es-MX',
              'quality': 'enhanced',
              'identifier': 'qa'
            },
          ],
        'getSpeechRateValidRange' => {'normal': '0.5'},
        _ => 1,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> emit(String method) => messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(MethodCall(method)),
          (_) {},
        );
    Future<void> finishUtterance() async {
      await emit('speak.onStart');
      await emit('speak.onComplete');
    }

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final speaker = container.read(newsSpeakerProvider);
    final narrator =
        JokeNarrator(container.read(jokeVoiceProvider), pause: (_) async {});
    addTearDown(narrator.dispose);
    await narrator.prepare();
    final narration = narrator.tell(jokes.first, reveal: () {});
    await _flush();
    expect(calls.where((call) => call.method == 'speak'), hasLength(1));
    await finishUtterance();
    await _flush();
    expect(calls.where((call) => call.method == 'speak'), hasLength(2));
    await finishUtterance();
    expect(await narration, isTrue);
    expect(
        calls
            .where((call) => call.method == 'setSpeechRate')
            .map((call) => call.arguments),
        [closeTo(.43, .001), closeTo(.52, .001), .5]);
    expect(
        calls
            .where((call) => call.method == 'setPitch')
            .map((call) => call.arguments),
        [1.04, 1.12, 1.0]);
    expect(await speaker.initialize(), isTrue);
    await speaker.speak('Noticia ficticia');
    final result = (speaker as NewsSpeechCompletion).speechResult!;
    await finishUtterance();
    expect(await result, NewsSpeechResult.completed);
  });

  test(
      'prioriza variantes españolas y prefiere calidad y red dentro de la variante',
      () {
    final sorted = rankedSpanishVoices([
      {'locale': 'en-US', 'name': 'English', 'quality': 'premium'},
      {'locale': 'es-ES', 'name': 'España'},
      {'locale': 'es-MX', 'name': 'México estándar'},
      {'locale': 'es-CL', 'name': 'Chile'},
      {'locale': 'es-MX', 'name': 'México neural', 'network_required': '1'},
      {'locale': 'es_US', 'name': 'Estados Unidos'},
      {'locale': 'es-419', 'name': 'Latinoamérica'},
    ]);
    expect(sorted.map((voice) => voice['name']), [
      'México neural',
      'México estándar',
      'Estados Unidos',
      'Latinoamérica',
      'Chile',
      'España',
    ]);
  });

  test('narra preparación, espera 800 ms y dice el remate con otra entrega',
      () async {
    final voice = _ControlledVoice();
    final delay = Completer<void>();
    final pauses = <Duration>[];
    final narrator = JokeNarrator(voice, pause: (duration) {
      pauses.add(duration);
      return delay.future;
    });
    await narrator.prepare();
    var revealed = false;
    final joke = jokes.first;
    final narration = narrator.tell(joke, reveal: () => revealed = true);
    await _flush();
    expect(voice.started, [(joke.setup, JokeDelivery.setup)]);
    expect(pauses, isEmpty);
    expect(await narrator.readQuestion('Otra locución'), isFalse);
    voice.completions.first.complete(true);
    await _flush();
    expect(pauses, [const Duration(milliseconds: 800)]);
    expect(revealed, isFalse);
    delay.complete();
    await _flush();
    expect(revealed, isTrue);
    expect(voice.started.last, (joke.punchline, JokeDelivery.punchline));
    voice.completions.last.complete(true);
    expect(await narration, isTrue);
    expect(voice.finished, [false]);
    narrator.dispose();
  });

  for (final duringPause in [false, true]) {
    test(
        'detener cancela el remate durante ${duringPause ? 'la pausa' : 'la preparación'}',
        () async {
      final voice = _ControlledVoice();
      final pause = Completer<void>();
      final narrator = JokeNarrator(voice, pause: (_) => pause.future);
      await narrator.prepare();
      var revealed = false;
      final narration =
          narrator.tell(jokes.first, reveal: () => revealed = true);
      await _flush();
      if (duringPause) {
        voice.completions.first.complete(true);
        await _flush();
      }
      await narrator.stop();
      pause.complete();
      expect(await narration, isFalse);
      expect(revealed, isFalse);
      expect(voice.started, hasLength(1));
      expect(voice.finished, [true]);
      narrator.dispose();
    });
  }

  test('sin voz española no intenta reproducir', () async {
    final voice = _ControlledVoice(available: false);
    final narrator = JokeNarrator(voice);
    await narrator.prepare();
    expect(narrator.status, JokeVoiceStatus.unavailable);
    expect(await narrator.tell(jokes.first, reveal: () {}), isFalse);
    expect(voice.started, isEmpty);
    narrator.dispose();
  });

  test('un fallo durante la preparación revela el remate como texto', () async {
    final voice = _ControlledVoice();
    final narrator = JokeNarrator(voice);
    await narrator.prepare();
    var revealed = false;
    final narration = narrator.tell(jokes.first, reveal: () => revealed = true);
    await _flush();
    voice.completions.first.complete(false);
    expect(await narration, isFalse);
    expect(revealed, isTrue);
    expect(narrator.status, JokeVoiceStatus.unavailable);
    narrator.dispose();
  });
}
