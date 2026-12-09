import 'dart:async';
import 'approved_jokes_test.dart' show expectedCategories;

import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/theme/app_colors.dart';
import 'package:agecare_app/core/theme/app_theme.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/entertainment/entertainment_progress.dart';
import 'package:agecare_app/features/entertainment/joke_narrator.dart';
import 'package:agecare_app/features/entertainment/jokes_bank.dart';
import 'package:agecare_app/features/entertainment/game_models.dart';
import 'package:agecare_app/features/entertainment/riddle_bank.dart';
import 'package:agecare_app/features/patients/presentation/screens/elder_games.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _GamesSession extends SessionController {
  @override
  Future<SessionUser?> build() async => const SessionUser(
        id: 'games-qa',
        fullName: 'Persona ficticia',
        email: 'qa@example.invalid',
        profile: RoleType.elder,
        emailVerified: true,
      );

  void clear() => state = const AsyncData(null);
}

class _LocalGames implements EntertainmentStorage {
  _LocalGames({this.failRead = false});

  final bool failRead;
  final data = <String, String>{};

  @override
  Future<String?> read(String account) async {
    if (failRead) throw StateError('QA storage error');
    return data[account];
  }

  @override
  Future<void> write(String account, String value) async {
    data[account] = value;
  }
}

class _DialogueProgress extends EntertainmentProgress {
  _DialogueProgress() : super(_LocalGames(), null);
  @override
  Joke dailyJoke(DateTime date) =>
      jokes.firstWhere((joke) => joke.id == 'e20261201_061',
          orElse: () => jokes.first);
}

class _PageVoice implements JokeVoice {
  _PageVoice({this.available = false, this.fail = false, this.pending = false});

  final bool available, fail, pending;
  final spoken = <String>[];
  int interrupted = 0;
  Completer<bool>? _active;

  @override
  Future<bool> prepare() async => available;

  @override
  Future<JokeSpeech> start(String text, JokeDelivery delivery) async {
    spoken.add(text);
    if (fail) throw StateError('QA voice error');
    if (!pending) return JokeSpeech(Future.value(true));
    final active = _active = Completer<bool>();
    return JokeSpeech(active.future);
  }

  @override
  Future<void> finish({required bool interrupt}) async {
    if (!interrupt) return;
    interrupted++;
    final active = _active;
    if (active != null && !active.isCompleted) active.complete(false);
  }
}

Future<void> _showGames(
  WidgetTester t, {
  double scale = 1,
  bool dark = false,
  EntertainmentStorage? storage,
  _PageVoice? voice,
  _GamesSession? session,
  EntertainmentProgress? progress,
}) async {
  await t.pumpWidget(ProviderScope(
    overrides: [
      sessionProvider.overrideWith(() => session ?? _GamesSession()),
      entertainmentStorageProvider.overrideWithValue(storage ?? _LocalGames()),
      jokeVoiceProvider.overrideWithValue(voice ?? _PageVoice()),
      if (progress != null)
        entertainmentProgressProvider.overrideWith((_) => progress),
    ],
    child: MaterialApp(
      theme: dark ? AppTheme.dark() : AppTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: scale == 2),
        child: child!,
      ),
      home: const Scaffold(body: ElderGames()),
    ),
  ));
  await t.pumpAndSettle();
}

Future<void> _visible(WidgetTester t, Finder target,
    {double delta = 180}) async {
  if (target.hitTestable().evaluate().isNotEmpty) return;
  if (target.evaluate().isEmpty) {
    final vertical = find.byWidgetPredicate((widget) =>
        widget is Scrollable && widget.axisDirection == AxisDirection.down);
    await t.scrollUntilVisible(target, delta, scrollable: vertical.first);
  } else {
    await t.ensureVisible(target);
  }
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, String label) async {
  final target = find.text(label);
  await _visible(t, target);
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader('NunitoSans')
      ..addFont(rootBundle.load('assets/fonts/NunitoSans.ttf'));
    await font.load();
  });

  testWidgets('E todas las categorías se eligen en teléfono al 200 %',
      (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await _showGames(t, scale: 2);
    await _tap(t, 'Chistes');
    for (final category in expectedCategories.keys) {
      await _tap(t, 'Elegir categoría');
      final option = find.byKey(Key('joke-category-$category'));
      final scroll = find.descendant(
          of: find.byKey(const Key('joke-category-options')),
          matching: find.byType(Scrollable));
      await t.scrollUntilVisible(option, 160, scrollable: scroll.first);
      await t.ensureVisible(option);
      await t.pumpAndSettle();
      expect(t.getSize(option).height, greaterThanOrEqualTo(64));
      final label = find.descendant(of: option, matching: find.text(category));
      expect(
          t.widget<Text>(label).style?.fontSize ??
              DefaultTextStyle.of(t.element(label)).style.fontSize,
          greaterThanOrEqualTo(20));
      await t.tap(option.hitTestable());
      await t.pumpAndSettle();
      final selection = find.byKey(const Key('joke-selected-category'));
      await _visible(t, selection, delta: -180);
      expect(t.widget<Text>(selection).data, category);
      expect(t.takeException(), isNull);
    }
  });

  testWidgets(
      'E diálogo muestra turnos previos y revela solo la última intervención',
      (t) async {
    await _showGames(t, progress: _DialogueProgress());
    await _tap(t, 'Chistes');
    const setup =
        '— Jaimito, muestra América en el mapa. — Aquí está. — Muy bien. Pedrito, ¿quién descubrió América?';
    const punchline = '¡Jaimito, señorita!';
    expect(find.text(setup), findsOneWidget);
    expect(find.text(punchline), findsNothing);
    await _tap(t, 'Ver el remate');
    expect(find.text(setup), findsOneWidget);
    expect(find.text(punchline), findsOneWidget);
  });

  testWidgets(
      'E elegir categoría interrumpe la voz y cancelar conserva el chiste',
      (t) async {
    final voice = _PageVoice(available: true, pending: true);
    await _showGames(t, voice: voice);
    await _tap(t, 'Chistes');
    final daily = jokes[dailyIndex(DateTime.now(), jokes.length)];
    await _tap(t, 'Cuéntame un chiste 🎤');
    final before = voice.interrupted;
    await _tap(t, 'Elegir categoría');
    expect(voice.interrupted, greaterThan(before));
    await t.tap(find.text('Cerrar categorías').hitTestable());
    await t.pumpAndSettle();
    expect(voice.spoken, [daily.setup]);
    expect(find.text(daily.setup), findsOneWidget);
    expect(find.text(daily.punchline), findsNothing);
  });

  testWidgets('los juegos abren pantallas dedicadas y tienen acciones',
      (t) async {
    await _showGames(t);
    await _tap(t, 'Conecta los puntos');
    await _tap(t, '4');
    await _visible(t, find.text('Vamos con calma. Busca el 1.'), delta: -180);
    expect(find.text('Vamos con calma. Busca el 1.'), findsOneWidget);
    for (var i = 1; i <= 5; i++) {
      await _tap(t, '$i');
    }
    await _visible(t, find.text('¡Figura completa!'), delta: -180);
    expect(find.text('¡Figura completa!'), findsOneWidget);
    await _tap(t, 'Empezar de nuevo');
    for (var i = 1; i <= 5; i++) {
      await _tap(t, '$i');
    }
    final suggestion = find.textContaining('Prueba la siguiente figura');
    await _visible(t, suggestion, delta: -180);
    expect(suggestion, findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Estrellas: 2 ⭐'), findsOneWidget);

    await _tap(t, 'Rompecabezas');
    await _tap(t, '3 × 3');
    expect(find.byType(GridView), findsOneWidget);
    await _tap(t, 'Ver paisaje de ayuda');
    expect(find.byType(GridView), findsNothing);
    await t.pageBack();
    await t.pumpAndSettle();
    await _tap(t, 'Encuentra las diferencias');
    await _tap(t, 'Dame una pista');
    expect(find.text('Pista: revisa sol.'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('el inicio de Juegos mantiene contraste AA en oscuro', (t) async {
    await _showGames(t, dark: true, storage: _LocalGames(failRead: true));

    for (final label in [
      'Juegos',
      'Elige una actividad y juega a tu ritmo.',
      'Estrellas: 0 ⭐',
      'No pudimos guardar el progreso en este dispositivo.',
    ]) {
      final text = find.text(label);
      expect(text.hitTestable(), findsOneWidget);
      final foreground = t
          .widget<RichText>(
              find.descendant(of: text, matching: find.byType(RichText)))
          .text
          .style!
          .color!;
      final background = SectionTone.joy.background(t.element(text));
      final a = foreground.computeLuminance();
      final b = background.computeLuminance();
      final contrast = a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
      expect(contrast, greaterThanOrEqualTo(4.5), reason: label);
    }
  });

  for (final (card, heading) in [
    ('Conecta los puntos', 'Conecta los puntos'),
    ('Rompecabezas', 'Rompecabezas'),
    ('Encuentra las diferencias', 'Encuentra las diferencias'),
    ('Memoria de parejas', 'Memoria de parejas'),
    ('Adivinanzas', 'Adivinanzas'),
    ('Sopa de letras sencilla', 'Sopa de letras sencilla'),
    ('Chistes', 'Chistes'),
  ]) {
    testWidgets('contraste oscuro en $card', (t) async {
      await _showGames(t, dark: true);
      await _tap(t, card);
      final visibleHeading = find.text(heading).hitTestable();
      expect(visibleHeading, findsOneWidget);
      final paragraph =
          find.descendant(of: visibleHeading, matching: find.byType(RichText));
      final ink = t.widget<RichText>(paragraph).text.style!.color!;
      final background = SectionTone.joy.background(t.element(visibleHeading));
      final light = ink.computeLuminance();
      final dark = background.computeLuminance();
      expect((light + .05) / (dark + .05), greaterThanOrEqualTo(4.5));
    });
  }

  testWidgets('sopa de 6 × 6 cabe sin desplazar a 320 px y 200 %', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 800);
    addTearDown(t.view.reset);
    await _showGames(t, scale: 2);
    await _tap(t, 'Sopa de letras sencilla');
    final board = find.byWidgetPredicate((widget) =>
        widget is SingleChildScrollView &&
        widget.scrollDirection == Axis.horizontal);
    final vertical = find.byWidgetPredicate((widget) =>
        widget is Scrollable && widget.axisDirection == AxisDirection.down);
    await t.scrollUntilVisible(board, 180, scrollable: vertical.first);
    final scroll =
        find.descendant(of: board, matching: find.byType(Scrollable));
    expect(t.state<ScrollableState>(scroll).position.maxScrollExtent,
        closeTo(0, .01));
    expect(t.takeException(), isNull);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('las tarjetas anchas de cada fila igualan su alto a $scale',
        (t) async {
      t.view.physicalSize = const Size(1000, 850);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await _showGames(t, scale: scale);
      final jokes = find.byKey(const ValueKey('activity-card-Chistes'));
      final dots =
          find.byKey(const ValueKey('activity-card-Conecta los puntos'));
      await _visible(t, find.text('Chistes'));
      final left = t.getRect(jokes);
      final right = t.getRect(dots);
      expect(left.top, right.top);
      expect(left.height, closeTo(right.height, .01));
      expect(right.left, greaterThan(left.right));
      expect(t.takeException(), isNull);
    });
  }

  for (final size in [
    const Size(360, 740),
    const Size(800, 1280),
    const Size(1280, 800)
  ]) {
    testWidgets('hub y siete actividades sin overflow en $size al 200 %',
        (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final voice = _PageVoice(available: true);
      await _showGames(t, scale: 2, voice: voice);
      expect(find.text('Juego del día'), findsOneWidget);
      for (final (label, bottom) in [
        ('Chistes', 'Otro chiste'),
        ('Conecta los puntos', 'Empezar de nuevo'),
        ('Rompecabezas', 'Otro paisaje'),
        ('Encuentra las diferencias', 'Otra escena'),
        ('Memoria de parejas', 'Nueva partida'),
        ('Adivinanzas', 'Otra adivinanza'),
        ('Sopa de letras sencilla', 'Nueva sopa'),
      ]) {
        await _tap(t, label);
        if (label == 'Rompecabezas') await _tap(t, '4 × 4');
        if (label == 'Memoria de parejas') await _tap(t, '8 parejas');
        if (label == 'Sopa de letras sencilla') await _tap(t, '8 × 8');
        await _visible(t, find.text(bottom));
        final action = find.ancestor(
            of: find.text(bottom), matching: find.byType(OutlinedButton));
        expect(t.getSize(action).height, greaterThanOrEqualTo(64));
        expect(t.takeException(), isNull, reason: label);
        await t.pageBack();
        await t.pumpAndSettle();
      }
    });
  }

  testWidgets('sin voz muestra ayuda, conserva el remate y Otro chiste',
      (t) async {
    final daily = jokes[dailyIndex(DateTime.now(), jokes.length)];
    await _showGames(t);
    await _tap(t, 'Chistes');
    expect(find.text('Chiste del día'), findsOneWidget);
    expect(find.text(daily.setup), findsOneWidget);
    expect(find.text(daily.punchline), findsNothing);
    expect(find.text('Cuéntame un chiste 🎤'), findsOneWidget);
    expect(find.textContaining('instala una voz en español'), findsOneWidget);
    await _tap(t, 'Cuéntame un chiste 🎤');
    expect(find.text('Falta una voz en español'), findsOneWidget);
    await _tap(t, 'Entendido');
    await _tap(t, 'Ver el remate');
    expect(find.text(daily.punchline), findsOneWidget);
    await _tap(t, '¡Me hizo reír! 😂');
    await _tap(t, 'Otro chiste');
    expect(find.text(daily.setup), findsNothing);
    expect(find.text(daily.punchline), findsNothing);
  });

  testWidgets('un error de voz revela el texto y conserva el control de audio',
      (t) async {
    final voice = _PageVoice(available: true, fail: true);
    await _showGames(t, voice: voice);
    await _tap(t, 'Chistes');
    await _tap(t, 'Cuéntame un chiste 🎤');
    final daily = jokes[dailyIndex(DateTime.now(), jokes.length)];
    expect(voice.spoken, [daily.setup]);
    expect(find.text(daily.punchline), findsOneWidget);
    expect(find.textContaining('instala una voz en español'), findsOneWidget);
    expect(find.text('Cuéntame un chiste 🎤'), findsOneWidget);
  });

  testWidgets('la adivinanza usa el narrador y deja reintentar sin castigo',
      (t) async {
    final voice = _PageVoice(available: true);
    await _showGames(t, voice: voice);
    await _tap(t, 'Adivinanzas');
    await _tap(t, 'Léemela');
    expect(voice.spoken, [riddles.first.question]);
    await _tap(t, riddles.first.options.first);
    expect(find.text('¡Casi! Probemos otra vez.'), findsOneWidget);
    await _tap(t, riddles.first.options[riddles.first.answer]);
    expect(find.textContaining('¡Acertaste!'), findsOneWidget);
  });

  for (final cause in [
    'cambiar sesión',
    'segundo plano',
    'salir de la pantalla'
  ]) {
    testWidgets('detiene al $cause sin decir el remate', (t) async {
      final voice = _PageVoice(available: true, pending: true);
      final session = _GamesSession();
      await _showGames(t, voice: voice, session: session);
      await _tap(t, 'Chistes');
      await _tap(t, 'Cuéntame un chiste 🎤');
      final before = voice.interrupted;
      switch (cause) {
        case 'cambiar sesión':
          session.clear();
        case 'segundo plano':
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
          await t.pump();
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        default:
          await t.pageBack();
      }
      await t.pumpAndSettle();
      expect(voice.interrupted, greaterThan(before));
      expect(voice.spoken, hasLength(1));
    });
  }
}
