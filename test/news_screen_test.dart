import 'dart:async';
import 'dart:convert';

import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/core/theme/app_theme.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/console/console_content.dart';
import 'package:agecare_app/features/news/news_screen.dart';
import 'package:agecare_app/features/patients/presentation/screens/elder_home.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher/url_launcher.dart';

Map<String, Object?> jsonItem([String title = 'Un jardín para la comunidad']) =>
    {
      'id': 'qa',
      'title': title,
      'summary': 'Vecinos cuidan un jardín compartido.',
      'source_name': 'Fuente QA',
      'source_url': 'https://example.org/noticia',
      'published_at': '2026-11-19T12:00:00Z',
      'category': 'comunidad',
    };
List<NewsItem> get items => NewsItem.parseFeed([
      jsonItem(),
      {...jsonItem('Segunda noticia'), 'id': 'qa-2', 'category': 'naturaleza'},
    ]);

class FakeSpeaker implements NewsSpeaker, NewsSpeechCompletion {
  bool available = true;
  int stops = 0, pauses = 0;
  Completer<void>? accepting;
  Completer<NewsSpeechResult>? _speech;
  final spoken = <String>[];

  @override
  Future<NewsSpeechResult>? get speechResult => _speech?.future;

  void end([NewsSpeechResult result = NewsSpeechResult.completed]) {
    final speech = _speech;
    if (speech != null && !speech.isCompleted) speech.complete(result);
  }

  @override
  Future<bool> initialize() async => available;
  @override
  Future<void> speak(String text) async {
    _speech = Completer<NewsSpeechResult>();
    spoken.add(text);
    await accepting?.future;
  }

  @override
  Future<void> pause() async {
    pauses++;
    end(NewsSpeechResult.interrupted);
  }

  @override
  Future<void> stop() async {
    stops++;
    end(NewsSpeechResult.interrupted);
  }
}

class FakeOpener implements UrlOpener {
  bool succeeds = true;
  final opened = <Uri>[];
  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return succeeds;
  }
}

class FakeSession extends SessionController {
  @override
  Future<SessionUser?> build() async => const SessionUser(
        id: 'qa',
        fullName: 'QA',
        email: 'qa@example.invalid',
        profile: RoleType.elder,
        emailVerified: true,
      );
  void clear() => state = const AsyncData(null);
}

class FakeRepository implements NewsRepository {
  final cancels = <CancelToken>[];
  @override
  Future<List<NewsItem>> load(CancelToken cancel) async {
    cancels.add(cancel);
    return items;
  }
}

Future<void> showNews(
  WidgetTester t, {
  Future<List<NewsItem>> Function()? feed,
  FakeSpeaker? speaker,
  FakeOpener? opener,
  double scale = 1,
  bool reduceMotion = false,
  bool workspaceFrame = false,
  ImageProvider<Object> Function(Uri, int)? imageSource,
}) async {
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        sessionProvider.overrideWith(FakeSession.new),
        newsFeedProvider.overrideWith(
          (_) => feed?.call() ?? Future.value(items),
        ),
        newsSpeakerProvider.overrideWithValue(speaker ?? FakeSpeaker()),
        // Sin publicaciones de la consola: la pantalla no hace peticiones reales.
        consoleFeedProvider.overrideWith((_, __) async => const []),
        newsUrlOpenerProvider.overrideWithValue(opener ?? FakeOpener()),
        if (imageSource != null)
          newsImageSourceProvider.overrideWithValue(imageSource),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: reduceMotion,
          ),
          child: child!,
        ),
        home: Scaffold(
          appBar: workspaceFrame ? AppBar(title: const Text('AgeCare')) : null,
          bottomNavigationBar:
              workspaceFrame ? const SizedBox(height: 80) : null,
          floatingActionButton: workspaceFrame
              ? FloatingActionButton.small(
                  onPressed: () {},
                  child: const Icon(Icons.auto_awesome_outlined))
              : null,
          body: const NewsScreen(),
        ),
      ),
    ),
  );
  await t.pump();
}

Finder card(int index) => find.byKey(ValueKey('news-card-$index'));

void setSize(WidgetTester t, Size size) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

Future<void> press(WidgetTester t, String label) async {
  final button = find.text(label).first;
  await t.ensureVisible(button);
  await t.tap(button);
  await t.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader('NunitoSans')
      ..addFont(rootBundle.load('assets/fonts/NunitoSans.ttf'));
    await font.load();
  });

  testWidgets('filtra solo las noticias cargadas y no consulta de nuevo',
      (t) async {
    setSize(t, const Size(360, 640));
    var loads = 0;
    await showNews(t, feed: () async {
      loads++;
      return items;
    });
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('news-category-filter')));
    await t.pumpAndSettle();
    await press(t, 'Ciencia');
    expect(find.text('No hay noticias de esta categoría entre las cargadas.'),
        findsOneWidget);
    expect(card(0), findsNothing);
    await t.tap(find.byKey(const Key('news-category-filter')));
    await t.pumpAndSettle();
    await press(t, 'Naturaleza');
    expect(card(0), findsNothing);
    expect(card(1), findsOneWidget);
    await t.tap(find.byKey(const Key('news-category-filter')));
    await t.pumpAndSettle();
    await press(t, 'Todas');
    expect(card(0), findsOneWidget);
    expect(loads, 1);
  });

  const emptyMessage = 'Hoy no hay noticias nuevas. Vuelve más tarde 🌤️';
  test('parser acepta items y lista; descarta entradas inválidas', () {
    expect(
      NewsItem.parseFeed({
        'items': [jsonItem()],
      }),
      hasLength(1),
    );
    expect(NewsItem.parseFeed([jsonItem()]), hasLength(1));
    for (final invalid in [
      null,
      42,
      {},
      {'items': 'bad'},
      [],
      {'items': []},
    ]) {
      expect(NewsItem.parseFeed(invalid), isEmpty);
    }
    final bad = [
      null,
      2,
      {'title': true},
      {...jsonItem(), 'title': ' '},
      {...jsonItem(), 'source_url': 'http://example.org'},
      {...jsonItem(), 'source_url': 'https://'},
      {...jsonItem(), 'source_url': 'https://user:pass@example.org'},
      {...jsonItem(), 'published_at': 'ayer'},
      {...jsonItem(), 'published_at': '2026-02-31T12:00:00Z'},
      {...jsonItem(), 'published_at': '2026-11-19T12:00:00'},
    ];
    expect(NewsItem.parseFeed(bad), isEmpty);
    expect(items.first.dateLabel, contains('noviembre'));
  });

  test(
    'opener de producción rechaza http antes de invocar el plugin',
    () async {
      expect(
        await NewsArticleOpener().open(Uri.parse('http://example.org')),
        isFalse,
      );
    },
  );

  group('Lector de noticias', () {
    final url = Uri.https('example.invalid', '/nota');

    test('usa el navegador integrado cuando está disponible', () async {
      final modes = <LaunchMode>[];
      final opener = NewsArticleOpener(
        supports: (mode) async {
          expect(mode, LaunchMode.inAppBrowserView);
          return true;
        },
        launch: (uri, {required mode}) async {
          expect(uri, url);
          modes.add(mode);
          return true;
        },
      );
      expect(await opener.open(url), isTrue);
      expect(modes, [LaunchMode.inAppBrowserView]);
    });

    for (final failure in ['sin soporte', 'devuelve false', 'excepción']) {
      test('usa el navegador externo cuando el integrado falla: $failure',
          () async {
        final modes = <LaunchMode>[];
        final opener = NewsArticleOpener(
          supports: (_) async => failure != 'sin soporte',
          launch: (uri, {required mode}) async {
            expect(uri, url);
            modes.add(mode);
            if (mode == LaunchMode.externalApplication) return true;
            if (failure == 'excepción') throw PlatformException(code: 'qa');
            return false;
          },
        );
        expect(await opener.open(url), isTrue);
        expect(modes, [
          if (failure != 'sin soporte') LaunchMode.inAppBrowserView,
          LaunchMode.externalApplication,
        ]);
      });
    }

    test('rechaza credenciales antes de consultar el navegador', () async {
      final opener = NewsArticleOpener(
        supports: (_) async => throw StateError('No debe consultar el plugin'),
      );
      expect(await opener.open(Uri.parse('https://qa:fake@example.invalid')),
          isFalse);
    });
  });

  group('Imágenes de noticias', () {
    const imageUrl = 'https://static.example.invalid/qa.png';
    const credit = 'Archivo ficticio QA';
    final picture = MemoryImage(base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAAPSURBVBhXY2BoaPjPgAwAHYQCAEOKrlAAAAAASUVORK5CYII=',
    ));
    final brokenPicture = MemoryImage(base64Decode('bm90IGEgcG5n'));
    List<NewsItem> withImage() => NewsItem.parseFeed([
          {...jsonItem(), 'image_url': imageUrl, 'image_credit': credit},
        ]);

    test('acepta una imagen HTTPS y un crédito opcionales', () {
      final item = withImage().single;
      expect(item.imageUrl, Uri.parse(imageUrl));
      expect(item.imageCredit, credit);
      expect(item.spokenText, items.first.spokenText);
    });

    test('ignora imágenes y créditos inválidos y conserva la noticia', () {
      for (final invalid in [
        12,
        '',
        'http://example.invalid/a.png',
        'https://qa:fake@example.invalid/qa.png',
        'https://@example.invalid/qa.png',
        'https://example..invalid/qa.png',
        'https://999.999.999.999/qa.png',
        'https://-example.invalid/qa.png',
        'https://example.invalid:99999/qa.png',
        'https://example.invalid/con espacio.png',
        'https://example.invalid/${List.filled(2048, 'a').join()}',
      ]) {
        final item = NewsItem.parseFeed([
          {
            ...jsonItem(),
            'image_url': invalid,
            'image_credit': List.filled(161, 'a').join()
          },
        ]).single;
        expect(item.imageUrl, isNull, reason: '$invalid');
        expect(item.imageCredit, isNull);
        expect(item.title, items.first.title);
      }
      final item = NewsItem.parseFeed([
        {...jsonItem(), 'image_url': imageUrl, 'image_credit': 42},
      ]).single;
      expect(item.imageUrl, Uri.parse(imageUrl));
      expect(item.imageCredit, isNull);
    });

    test('acepta el feed anterior sin campos de imagen', () {
      expect(items.first.imageUrl, isNull);
      expect(items.first.imageCredit, isNull);
    });

    testWidgets('tarjeta carga imagen en memoria con recorte y descripción',
        (t) async {
      setSize(t, const Size(360, 740));
      await showNews(t,
          feed: () async => withImage(),
          imageSource: (uri, cacheWidth) {
            expect(uri, Uri.parse(imageUrl));
            expect(cacheWidth, inInclusiveRange(1, 1600));
            return picture;
          });
      final frame = find.byKey(const ValueKey('news-image-frame'));
      await t.runAsync(() => precacheImage(picture, t.element(frame)));
      await t.pumpAndSettle();

      final decoded =
          find.descendant(of: frame, matching: find.byType(RawImage));
      expect(t.widget<RawImage>(decoded).image, isNotNull);
      expect(t.widget<RawImage>(decoded).fit, BoxFit.cover);
      final image = find.descendant(of: frame, matching: find.byType(Image));
      expect(t.widget<Image>(image).semanticLabel,
          'Imagen de la noticia: ${items.first.title}');
      final size = t.getSize(frame);
      expect(size.width / size.height, closeTo(16 / 9, .001));
      final clip = find.ancestor(of: frame, matching: find.byType(ClipRRect));
      expect(t.widget<ClipRRect>(clip.first).borderRadius,
          BorderRadius.circular(24));
      expect(t.getRect(frame).bottom,
          lessThan(t.getTopLeft(find.text(items.first.title)).dy));
    });

    testWidgets('si falla la carga, queda el emoji en el mismo marco',
        (t) async {
      setSize(t, const Size(360, 740));
      await showNews(t,
          feed: () async => withImage(), imageSource: (_, __) => brokenPicture);
      final frame = find.byKey(const ValueKey('news-image-frame'));
      final before = t.getRect(frame);
      await t.runAsync(() =>
          precacheImage(brokenPicture, t.element(frame), onError: (_, __) {}));
      await t.pumpAndSettle();
      expect(t.getRect(frame), before);
      expect(find.descendant(of: frame, matching: find.text('🌱')),
          findsOneWidget);
      expect(find.descendant(of: frame, matching: find.byType(RawImage)),
          findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('sin imagen se mantiene el emoji y no se solicita un recurso',
        (t) async {
      await showNews(t,
          imageSource: (_, __) => throw StateError('No debe cargar'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('news-image-frame')), findsNothing);
      expect(find.descendant(of: card(0), matching: find.text('🌱')),
          findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('el panel horizontal muestra imagen grande y crédito',
        (t) async {
      setSize(t, const Size(1280, 800));
      await showNews(t,
          feed: () async => withImage(), imageSource: (_, __) => picture);
      final detail = find.byKey(const ValueKey('news-detail-0'));
      final frame = find.descendant(
          of: detail, matching: find.byKey(const ValueKey('news-image-frame')));
      await t.runAsync(() => precacheImage(picture, t.element(frame)));
      await t.pumpAndSettle();
      final creditText =
          find.descendant(of: detail, matching: find.text('Imagen: $credit'));
      expect(
          t.widget<Text>(creditText).style!.fontSize, greaterThanOrEqualTo(20));
      expect(t.getSize(frame).width, greaterThan(t.getSize(card(0)).width));
      expect(find.descendant(of: card(0), matching: find.byType(Image)),
          findsNothing);
      expect(find.descendant(of: detail, matching: find.byType(RawImage)),
          findsOneWidget);
      await t.ensureVisible(creditText);
      expect(t.takeException(), isNull);
    });
  });

  test('el adaptador distingue fin, pausa y error del canal de voz', () async {
    const channel = MethodChannel('flutter_tts');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return 1;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> emit(String method) => messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(MethodCall(method)),
          (_) {},
        );

    final speaker = DeviceNewsSpeaker();
    final text = items.first.spokenText;
    expect(await speaker.initialize(), isTrue);
    expect(calls.where((call) => call.method == 'setLanguage').single.arguments,
        'es');
    await speaker.speak(text);
    final firstAttempt = speaker.speechResult!;
    await emit('speak.onStart');
    await speaker.pause();
    expect(await firstAttempt, NewsSpeechResult.interrupted);

    await speaker.speak(text);
    final resumed = speaker.speechResult!;
    await emit('speak.onCancel'); // Notification from the old command.
    await emit('speak.onContinue');
    await emit('speak.onComplete');
    expect(await resumed, NewsSpeechResult.completed);

    await speaker.speak(text);
    final failed = speaker.speechResult!;
    await emit('speak.onError');
    expect(await failed, NewsSpeechResult.failed);
  });

  testWidgets('carga sin peticiones reales', (t) async {
    final semantics = t.ensureSemantics();
    final pending = Completer<List<NewsItem>>();
    await showNews(t, feed: () => pending.future);
    expect(find.byKey(const ValueKey('news-skeleton-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('news-skeleton-1')), findsOneWidget);
    expect(find.bySemanticsLabel('Cargando noticias'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    pending.complete([]);
    await t.pump();
    semantics.dispose();
  });

  for (final entry in <(Object, String)>[
    (StateError('qa'), 'No pudimos cargar las noticias.'),
    (ApiException.network(), 'No hay conexión.'),
    (
      const ApiException(statusCode: 403, code: 'FORBIDDEN', message: 'qa'),
      'Noticias está disponible para adultos mayores y familiares.',
    ),
  ]) {
    testWidgets('error ${entry.$2} y reintento', (t) async {
      var attempts = 0;
      await showNews(
        t,
        feed: () async {
          attempts++;
          if (attempts == 1) throw entry.$1;
          return [];
        },
      );
      await t.pumpAndSettle();
      expect(find.textContaining(entry.$2), findsOneWidget);
      await t.tap(find.text('Reintentar'));
      await t.pumpAndSettle();
      expect(attempts, 2);
      expect(find.text(emptyMessage), findsOneWidget);
    });
  }

  testWidgets('vacío', (t) async {
    await showNews(t, feed: () async => []);
    await t.pumpAndSettle();
    expect(find.text(emptyMessage), findsOneWidget);
    expect(find.text('Actualizar'), findsOneWidget);
  });

  testWidgets('enlace HTTPS y fallo comprensible', (t) async {
    final opener = FakeOpener();
    await showNews(t, opener: opener);
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Leer la nota').first);
    await t.tap(find.text('Leer la nota').first);
    await t.pumpAndSettle();
    expect(opener.opened.single.scheme, 'https');
    opener.succeeds = false;
    await t.tap(find.text('Leer la nota').first);
    await t.pumpAndSettle();
    expect(find.textContaining('No pudimos abrir la noticia.'), findsOneWidget);
  });

  testWidgets('pantalla rechaza HTTP incluso con modelo inyectado', (t) async {
    final opener = FakeOpener();
    final safe = items.first;
    final unsafe = NewsItem(
      id: safe.id,
      title: safe.title,
      summary: safe.summary,
      sourceName: safe.sourceName,
      sourceUrl: Uri.parse('http://example.org'),
      publishedAt: safe.publishedAt,
      category: safe.category,
    );
    await showNews(t, opener: opener, feed: () async => [unsafe]);
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Leer la nota'));
    await t.tap(find.text('Leer la nota'));
    await t.pumpAndSettle();
    expect(opener.opened, isEmpty);
    expect(find.textContaining('No pudimos abrir la noticia.'), findsOneWidget);
  });

  testWidgets('TTS individual, pausa, reanuda, navega y se detiene al salir', (
    t,
  ) async {
    final speaker = FakeSpeaker();
    await showNews(t, speaker: speaker);
    await t.pumpAndSettle();
    await press(t, 'Escuchar');
    expect(speaker.spoken.single, items.first.spokenText);
    expect(find.text('Leyendo: ${items.first.title}'), findsOneWidget);
    expect(find.descendant(of: card(0), matching: find.text('En lectura')),
        findsOneWidget);
    await press(t, 'Pausar');
    expect(speaker.pauses, 1);
    expect(find.text('En pausa: ${items.first.title}'), findsOneWidget);
    expect(find.descendant(of: card(0), matching: find.text('En pausa')),
        findsOneWidget);
    await press(t, 'Reanudar');
    expect(speaker.spoken, [items.first.spokenText, items.first.spokenText]);
    await press(t, 'Siguiente');
    expect(speaker.spoken.last, items.last.spokenText);
    expect(find.descendant(of: card(1), matching: find.text('En lectura')),
        findsOneWidget);
    await press(t, 'Anterior');
    expect(speaker.spoken.last, items.first.spokenText);
    final before = speaker.stops;
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpAndSettle();
    expect(speaker.stops, greaterThan(before));
  });

  testWidgets('Escuchar todas avanza solo al terminar cada lectura', (t) async {
    final speaker = FakeSpeaker();
    await showNews(t, speaker: speaker);
    await press(t, 'Escuchar todas 🔊');
    expect(speaker.spoken, [items.first.spokenText]);
    speaker.end();
    await t.pumpAndSettle();
    expect(speaker.spoken, items.map((item) => item.spokenText));
    expect(find.text('Leyendo: ${items.last.title}'), findsOneWidget);
    speaker.end();
    await t.pumpAndSettle();
    expect(find.text('Terminó la lectura.'), findsOneWidget);
    expect(find.text('Pausar'), findsNothing);
    expect(speaker.spoken, hasLength(2));
  });

  testWidgets('lectura individual no encadena la siguiente', (t) async {
    final speaker = FakeSpeaker();
    await showNews(t, speaker: speaker);
    await press(t, 'Escuchar');
    speaker.end();
    await t.pumpAndSettle();
    expect(speaker.spoken, [items.first.spokenText]);
    expect(find.text('Terminó la lectura.'), findsOneWidget);
  });

  testWidgets('actualizar detiene la cola y vuelve a cargar', (t) async {
    final speaker = FakeSpeaker();
    var loads = 0;
    await showNews(t, speaker: speaker, feed: () async {
      loads++;
      return items;
    });
    await press(t, 'Escuchar todas 🔊');
    await press(t, 'Actualizar');
    speaker.end();
    await t.pumpAndSettle();
    expect(loads, 2);
    expect(speaker.stops, greaterThan(0));
    expect(speaker.spoken, hasLength(1));
    expect(find.text('Pausar'), findsNothing);
  });

  testWidgets('ir al fondo cancela incluso una orden pendiente', (t) async {
    final speaker = FakeSpeaker()..accepting = Completer<void>();
    await showNews(t, speaker: speaker);
    await press(t, 'Escuchar todas 🔊');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    speaker.end();
    speaker.accepting!.complete();
    await t.pump();
    expect(speaker.stops, greaterThan(0));
    expect(speaker.spoken, hasLength(1));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('Pausar'), findsNothing);
  });

  testWidgets(
      'un fallo tardío se anuncia y permite consultar cómo instalar voz',
      (t) async {
    final speaker = FakeSpeaker();
    await showNews(t, speaker: speaker);
    await press(t, 'Escuchar todas 🔊');
    speaker.end(NewsSpeechResult.failed);
    await t.pumpAndSettle();
    expect(find.textContaining('No pudimos reproducir la voz'), findsOneWidget);
    expect(find.text('Pausar'), findsNothing);
    await press(t, 'Escuchar todas 🔊');
    expect(find.text('Falta una voz en español'), findsOneWidget);
  });

  testWidgets('sesión cancela feed y detiene voz', (t) async {
    final repo = FakeRepository();
    final speaker = FakeSpeaker();
    final session = FakeSession();
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(() => session),
        newsRepositoryProvider.overrideWithValue(repo),
        newsSpeakerProvider.overrideWithValue(speaker),
        consoleFeedProvider.overrideWith((_, __) async => const []),
      ],
    );
    addTearDown(container.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: NewsScreen())),
      ),
    );
    await t.pumpAndSettle();
    expect(repo.cancels, hasLength(1));
    final before = speaker.stops;
    session.clear();
    await t.pumpAndSettle();
    expect(repo.cancels.single.isCancelled, isTrue);
    expect(speaker.stops, greaterThan(before));
    expect(find.text(items.first.title), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('motor no disponible permite seguir leyendo', (t) async {
    await showNews(t, speaker: FakeSpeaker()..available = false);
    await t.pumpAndSettle();
    expect(
      find.textContaining('La voz en español no está disponible'),
      findsOneWidget,
    );
    expect(find.text('Escuchar'), findsWidgets);
    expect(find.text('Leer la nota'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  for (final layout in [
    (const Size(360, 740), false, false),
    (const Size(800, 1280), true, false),
    (const Size(1024, 768), false, true),
    (const Size(780, 360), true, false),
  ]) {
    final (size, grid, split) = layout;
    for (final scale in [1.0, 2.0]) {
      testWidgets('Noticias en $size a escala $scale', (t) async {
        setSize(t, size);
        await showNews(t, scale: scale);
        await t.pumpAndSettle();

        final heading = t.widget<Text>(find.text('Noticias 📰'));
        expect(heading.style?.fontFamily, 'NunitoSans');
        expect(heading.style?.fontSize, 34);
        expect(find.text('Buenas noticias para tu día'), findsOneWidget);
        expect(find.text(formatNewsDate(DateTime.now())), findsOneWidget);
        expect(find.text('Noticia del día'), findsWidgets);
        final first = t.getRect(card(0));
        if (grid) {
          final second = t.getRect(card(1));
          expect(second.left, greaterThan(first.right));
          expect(second.top, first.top);
        } else if (split) {
          final detail = find.byKey(const ValueKey('news-detail-0'));
          expect(t.getRect(detail).left, greaterThan(first.right));
          expect(first.width / size.width, closeTo(.40, .04));
          expect(t.getSize(detail).width, greaterThan(first.width));
        } else {
          final second = t.getRect(card(1));
          expect(second.left, first.left);
          expect(second.top, greaterThan(first.bottom));
        }

        if (scale == 2) {
          await press(t, 'Escuchar todas 🔊');
          expect(find.text('Leyendo: ${items.first.title}'), findsOneWidget);
          await press(t, 'Siguiente');
          expect(find.text('Leyendo: ${items.last.title}'), findsOneWidget);
        }
        final actionPanel = split
            ? find.byKey(ValueKey('news-detail-${scale == 2 ? 1 : 0}'))
            : card(0);
        final actions = find.descendant(
            of: actionPanel, matching: find.text('Leer la nota'));
        await t.ensureVisible(actions);
        await t.pumpAndSettle();
        expect(actions.hitTestable(), findsOneWidget);
        if (scale == 1) {
          final listen =
              find.descendant(of: actionPanel, matching: find.text('Escuchar'));
          expect(t.getCenter(actions).dy, t.getCenter(listen).dy);
          final button =
              find.ancestor(of: actions, matching: find.byType(OutlinedButton));
          expect(t.getSize(button).height, greaterThanOrEqualTo(64));
        }
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets('en teléfono la tarjeta expande sin desplazar su inicio',
      (t) async {
    setSize(t, const Size(360, 740));
    await showNews(t, reduceMotion: true);
    await t.pumpAndSettle();
    final title = find.text(items.last.title);
    await t.ensureVisible(title);
    await t.pumpAndSettle();
    final before = t.getRect(card(1));
    await t.tap(title);
    await t.pumpAndSettle();
    expect(t.getRect(card(1)).top, before.top);
    expect(t.getRect(card(1)).height, greaterThan(before.height));
    final surface =
        find.descendant(of: card(1), matching: find.byType(AnimatedContainer));
    expect(t.widget<AnimatedContainer>(surface.first).duration, Duration.zero);
    expect(
        find.descendant(of: card(1), matching: find.byIcon(Icons.expand_less)),
        findsOneWidget);
  });

  testWidgets('en horizontal seleccionar cambia el panel de lectura',
      (t) async {
    setSize(t, const Size(1024, 768));
    await showNews(t);
    await t.pumpAndSettle();
    final title = find.text(items.last.title);
    await t.ensureVisible(title);
    await t.tap(title);
    await t.pumpAndSettle();
    final detail = find.byKey(const ValueKey('news-detail-1'));
    expect(find.descendant(of: detail, matching: title), findsOneWidget);
    expect(find.text('Noticia del día'), findsNothing);
    expect(find.text('⭐ Noticia del día'), findsOneWidget);
    expect(find.byKey(const ValueKey('news-detail-0')), findsNothing);
  });

  testWidgets('el panel de lectura conserva el desplazamiento al reproducir',
      (t) async {
    setSize(t, const Size(1024, 768));
    await showNews(t,
        feed: () async => NewsItem.parseFeed([
              {
                ...jsonItem(),
                'summary': List.filled(45, 'Resumen de prueba sobre un jardín.')
                    .join(' '),
              },
            ]));
    await t.pumpAndSettle();
    const detailKey = ValueKey('news-detail-0');
    final action = find.descendant(
        of: find.byKey(detailKey), matching: find.text('Escuchar'));
    final scrollable = find.descendant(
      of: find.byKey(const ValueKey<Key?>(detailKey)),
      matching: find.byType(Scrollable),
    );
    await t.drag(scrollable, const Offset(0, -350));
    await t.pumpAndSettle();
    final offset = t.state<ScrollableState>(scrollable).position.pixels;
    expect(offset, greaterThan(0));
    await t.tap(action);
    await t.pumpAndSettle();
    expect(find.text('Pausar'), findsOneWidget);
    expect(t.state<ScrollableState>(scrollable).position.pixels, offset);
  });

  for (final size in [
    const Size(1024, 768),
    const Size(1280, 800),
    const Size(1366, 1024),
  ]) {
    testWidgets('índice compacto y encabezado de dos líneas en $size',
        (t) async {
      setSize(t, size);
      final feed = NewsItem.parseFeed([
        for (var index = 0; index < 7; index++)
          {
            ...jsonItem(
                'Noticia ${index + 1}: vecinos cuidan juntos un jardín comunitario'),
            'id': 'tablet-$index',
          },
      ]);
      await showNews(t, feed: () async => feed, workspaceFrame: true);
      await t.pumpAndSettle();

      for (var index = 0; index < 4; index++) {
        final entry = card(index);
        final title =
            find.descendant(of: entry, matching: find.text(feed[index].title));
        expect(title.hitTestable(), findsOneWidget);
        expect(t.widget<Text>(title).maxLines, 2);
        expect(t.widget<Text>(title).style?.fontSize, greaterThanOrEqualTo(20));
        expect(t.getSize(entry).height, greaterThanOrEqualTo(64));
        expect(t.getRect(entry).bottom, lessThanOrEqualTo(size.height - 80));
        expect(
            find.descendant(
                of: entry, matching: find.text(feed[index].summary)),
            findsNothing);
        expect(
            find.descendant(of: entry, matching: find.byType(OutlinedButton)),
            findsNothing);
      }
      final firstTop = t.getTopLeft(card(0)).dy;
      final headingTop = t.getTopLeft(find.text('Noticias 📰')).dy;
      expect(firstTop - headingTop, lessThan(104));
      expect(t.getCenter(find.text('Buenas noticias para tu día')).dy,
          t.getCenter(find.text(formatNewsDate(DateTime.now()))).dy);
      expect(
          t.getCenter(find.text('Escuchar todas 🔊')).dx,
          greaterThan(
              t.getCenter(find.text('Buenas noticias para tu día')).dx));

      final feature = find.text('Noticia del día');
      final badge = find.text('⭐ Noticia del día');
      expect(feature, findsOneWidget);
      expect(find.descendant(of: card(0), matching: badge), findsOneWidget);
      expect(t.widget<Text>(feature).style!.fontSize!,
          greaterThan(t.widget<Text>(badge).style!.fontSize!));
      final firstMaterial =
          find.descendant(of: card(0), matching: find.byType(Material));
      final defaultSelection = t.widget<Material>(firstMaterial.first);
      expect(defaultSelection.color, const Color(0xffd9eceb));
      expect((defaultSelection.shape! as RoundedRectangleBorder).side.color,
          const Color(0xff0e7c7b));

      await t.tap(card(3));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('news-detail-3')), findsOneWidget);
      expect(feature, findsNothing);
      expect(badge, findsOneWidget);
      final selected =
          find.descendant(of: card(3), matching: find.byType(Material));
      expect(t.widget<Material>(selected.first).color, defaultSelection.color);
      expect(t.takeException(), isNull);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('acciones encima del reproductor en $size a escala $scale',
          (t) async {
        setSize(t, size);
        final longSummary =
            List.filled(60, 'Resumen ficticio con varias palabras.').join(' ');
        final speaker = FakeSpeaker();
        final opener = FakeOpener();
        await showNews(
          t,
          scale: scale,
          speaker: speaker,
          opener: opener,
          workspaceFrame: true,
          feed: () async => NewsItem.parseFeed([
            {...jsonItem(), 'summary': longSummary},
            {
              ...jsonItem('Otra noticia de prueba'),
              'id': 'long-2',
              'summary': longSummary
            },
          ]),
        );
        await t.pumpAndSettle();
        await press(t, 'Escuchar todas 🔊');

        final player = find.byKey(const ValueKey('news-player'));
        final viewport = find.byType(NestedScrollView);
        expect(t.getRect(viewport).bottom, closeTo(t.getRect(player).top, .01));

        for (final index in [0, 1]) {
          final detail = find.byKey(ValueKey('news-detail-$index'));
          final source =
              find.descendant(of: detail, matching: find.text('Leer la nota'));
          for (final action in [
            source,
            find.descendant(of: detail, matching: find.text('Escuchar'))
          ]) {
            expect(action.hitTestable(), findsOneWidget);
            final button = find.ancestor(
                of: action, matching: find.byType(OutlinedButton));
            expect(t.getRect(button).bottom,
                lessThanOrEqualTo(t.getRect(player).top));
            expect(t.getSize(button).height, greaterThanOrEqualTo(64));
          }
          await t.tap(source);
          await t.pumpAndSettle();
          if (index == 0) {
            expect(find.text('Siguiente').hitTestable(), findsOneWidget);
            await press(t, 'Siguiente');
          }
        }
        expect(opener.opened, hasLength(2));
        expect(speaker.spoken, hasLength(2));
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets('el índice horizontal admite selección con Tab y Enter',
      (t) async {
    setSize(t, const Size(1024, 768));
    await showNews(t);
    await t.pumpAndSettle();
    // Filtro, escuchar, actualizar y dos noticias.
    for (var index = 0; index < 5; index++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
    }
    final title =
        find.descendant(of: card(1), matching: find.text(items.last.title));
    expect(Focus.of(t.element(title)).hasPrimaryFocus, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('news-detail-1')), findsOneWidget);
  });

  testWidgets('las categorías muestran emoji y nombre en un mismo grupo',
      (t) async {
    final semantics = t.ensureSemantics();
    await showNews(t,
        feed: () async => NewsItem.parseFeed([
              jsonItem(),
              {...jsonItem('Segunda noticia'), 'category': 'Bienestar'},
            ]));
    await t.pumpAndSettle();
    for (final entry in [(0, '🌱', 'Comunidad'), (1, '✨', 'Bienestar')]) {
      final (index, emoji, label) = entry;
      expect(find.descendant(of: card(index), matching: find.text(emoji)),
          findsOneWidget);
      expect(find.descendant(of: card(index), matching: find.text(label)),
          findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('$emoji $label')), findsWidgets);
    }
    semantics.dispose();
  });

  testWidgets('Tab y Enter activan Escuchar todas con teclado', (t) async {
    final speaker = FakeSpeaker();
    await showNews(t, speaker: speaker);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(speaker.spoken, [items.first.spokenText]);
  });

  for (final size in [const Size(360, 740), const Size(1024, 768)]) {
    testWidgets('arrastrar desde arriba actualiza en $size', (t) async {
      setSize(t, size);
      var loads = 0;
      await showNews(t, feed: () async {
        loads++;
        return items;
      });
      await t.pumpAndSettle();
      await t.dragFrom(Offset(80, 240), const Offset(0, 360));
      await t.pumpAndSettle();
      expect(loads, 2);
    });
  }

  testWidgets('acceso desde Mi espacio selecciona noticias 11', (t) async {
    int? selected;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ElderHome(
            name: 'QA',
            overview: const SizedBox.shrink(),
            onSelect: (index) => selected = index,
          ),
        ),
      ),
    );
    await t.scrollUntilVisible(find.byKey(const Key('elder-news')), 120);
    expect(find.text('Noticias 📰'), findsOneWidget);
    expect(find.text('Buenas noticias para tu día'), findsOneWidget);
    await t.tap(find.byKey(const Key('elder-news')));
    expect(selected, 11);
    expect(t.takeException(), isNull);
  });
}
