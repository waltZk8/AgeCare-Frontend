import 'package:agecare_app/features/entertainment/joke_narrator.dart';
import 'dart:io';

import 'package:agecare_app/core/diagnostics/usage_events.dart';
import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/providers/core_providers.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/console/console_catalog.dart';
import 'package:agecare_app/features/console/console_content.dart';
import 'package:agecare_app/features/console/console_flags.dart';
import 'package:agecare_app/features/marketplace/market_screen.dart';
import 'package:agecare_app/features/moderation/report_action.dart';
import 'package:agecare_app/features/news/news_speaker.dart';
import 'package:agecare_app/features/settings/terms_screen.dart';
import 'package:agecare_app/features/settings/terms_gate.dart';
import 'package:agecare_app/features/support/support_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Session extends SessionController {
  @override
  Future<SessionUser?> build() async => const SessionUser(
      id: 'family',
      fullName: 'QA',
      email: 'family@example.invalid',
      profile: RoleType.family,
      emailVerified: true);
}

class _Speaker implements NewsSpeaker {
  final spoken = <String>[];
  @override
  Future<bool> initialize() async => true;
  @override
  Future<void> speak(String text) async => spoken.add(text);
  @override
  Future<void> pause() async {}
  @override
  Future<void> stop() async {}
}

class _Audio implements ConsoleAudio {
  _Audio({this.works = true});
  final bool works;
  final played = <Uri>[];
  @override
  Future<bool> play(Uri uri) async {
    played.add(uri);
    return works;
  }

  @override
  Future<void> stop() async {}
}

class _Opener implements ConsoleLinkOpener {
  final opened = <Uri>[];
  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return true;
  }
}

Future<void> mount(
    WidgetTester tester, Widget screen, Object? Function(RequestOptions) api,
    {List<Override> overrides = const []}) async {
  final dio = Dio();
  dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
    final data = api(request);
    if (data is DioException) {
      handler.reject(data);
    } else if (data is int) {
      handler.reject(DioException(
          requestOptions: request,
          response: Response(requestOptions: request, statusCode: data)));
    } else {
      handler.resolve(
          Response(requestOptions: request, statusCode: 200, data: data));
    }
  }));
  final client = ApiClient(dioClient: dio);
  final container = ProviderContainer(overrides: [
    apiClientProvider.overrideWithValue(client),
    sessionProvider.overrideWith(_Session.new),
    ...overrides,
  ]);
  addTearDown(container.dispose);
  addTearDown(client.dispose);
  await container.read(sessionProvider.future);
  await tester.pumpWidget(UncontrolledProviderScope(
      container: container, child: MaterialApp(home: Scaffold(body: screen))));
  await tester.pumpAndSettle();
}

class _TeamJokeVoice implements JokeVoice {
  final heard = <(String, JokeDelivery)>[];

  @override
  Future<bool> prepare() async => true;

  @override
  Future<JokeSpeech> start(String text, JokeDelivery delivery) async {
    heard.add((text, delivery));
    return JokeSpeech(Future.value(true));
  }

  @override
  Future<void> finish({required bool interrupt}) async {}
}

void main() {
  testWidgets(
      'F ticket cerrado conserva la respuesta no entregada y permite abrir otro',
      (t) async {
    await mount(
        t,
        const SupportScreen(),
        (_) => {
              'items': [
                {
                  'id': 'closed',
                  'subject': 'Caso cerrado',
                  'message': 'Consulta QA',
                  'closed': true,
                  'replies': [
                    {
                      'id': 'reply',
                      'body': 'Texto que debe conservarse',
                      'delivery_state': 'rejected',
                      'delivery_error_code': 'TICKET_CLOSED'
                    }
                  ]
                }
              ]
            });
    expect(find.text('Ticket cerrado'), findsOneWidget);
    expect(find.text('Tú: Texto que debe conservarse'), findsOneWidget);
    expect(find.textContaining('no se entregó'), findsOneWidget);
    expect(find.text('Responder'), findsNothing);
    final create = find.text('Abrir un ticket nuevo');
    await t.ensureVisible(create);
    await t.pumpAndSettle();
    await t.tap(create.hitTestable());
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, 'Asunto').hitTestable(),
        findsOneWidget);
  });
  testWidgets('F rechazo directo TICKET_CLOSED se explica en español',
      (t) async {
    await mount(t, const SupportScreen(), (request) {
      if (request.method == 'POST') {
        return DioException(
            requestOptions: request,
            response: Response(requestOptions: request, statusCode: 409, data: {
              'error': {'code': 'TICKET_CLOSED'}
            }));
      }
      return {
        'items': [
          {
            'id': 'qa',
            'subject': 'Caso QA',
            'message': 'Consulta',
            'replies': []
          }
        ]
      };
    });
    await t.ensureVisible(find.text('Responder'));
    await t.pumpAndSettle();
    await t.tap(find.text('Responder').hitTestable());
    await t.pumpAndSettle();
    await t.enterText(
        find.byKey(const Key('ticket-reply')), 'Conservar este texto');
    await t.tap(find.text('Enviar respuesta'));
    await t.pumpAndSettle();
    expect(find.textContaining('ticket está cerrado'), findsOneWidget);
    expect(find.text('Abrir un ticket nuevo'), findsOneWidget);
    expect(
        t
            .widget<TextField>(find.byKey(const Key('ticket-reply')))
            .controller!
            .text,
        'Conservar este texto');
  });
  test('usage events and console screens are on without build flags', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(usageEnabledProvider), isTrue);
    expect(consoleScreensEnabled, isTrue);
  });

  test('usage events carry platform and the version declared in pubspec',
      () async {
    final sent = <Map<String, String>>[];
    final queue = UsageQueue((events, _) async => sent.addAll(events));
    addTearDown(queue.clear);
    for (var i = 0; i < UsageQueue.batchSize; i++) {
      queue.opened(UsageFeature.photos);
    }
    await Future<void>.delayed(Duration.zero);
    final declared = RegExp(r'^version:\s*([0-9.]+)', multiLine: true)
        .firstMatch(File('pubspec.yaml').readAsStringSync())![1];
    expect(sent.first['platform'], 'android');
    expect(sent.first['app_version'], declared);
  });

  testWidgets('ticket shows own replies and sends a new one with a stable id',
      (t) async {
    final posts = <RequestOptions>[];
    var fail = true;
    await mount(t, const SupportScreen(), (request) {
      if (request.method == 'POST') {
        posts.add(request);
        if (fail) {
          fail = false;
          return 503;
        }
        return {'id': 'reply'};
      }
      return {
        'items': [
          {
            'id': 'qa',
            'subject': 'Caso QA',
            'message': 'Mensaje',
            'ticket_number': 1482,
            'reply': 'Respuesta del equipo',
            'can_rate': false,
            'replies': [
              {'id': 'old', 'body': 'Mi respuesta anterior'}
            ],
          }
        ]
      };
    });
    expect(find.text('Tú: Mi respuesta anterior'), findsOneWidget);
    await t.ensureVisible(find.text('Responder'));
    await t.pumpAndSettle();
    await t.tap(find.text('Responder'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('ticket-reply')), 'Sigue igual');
    await t.tap(find.text('Enviar respuesta'));
    await t.pumpAndSettle();
    expect(find.textContaining('No pudimos enviar'), findsOneWidget);
    await t.tap(find.text('Enviar respuesta'));
    await t.pumpAndSettle();
    expect(posts.map((p) => p.path).toSet(), {'/support/tickets/qa/replies'});
    expect(posts[0].data['body'], 'Sigue igual');
    expect(posts[1].data['reply_id'], posts[0].data['reply_id']);
    expect(find.byKey(const Key('ticket-reply')), findsNothing);
  });

  testWidgets('tickets from an older server have no reply history', (t) async {
    await mount(
        t,
        const SupportScreen(),
        (_) => {
              'items': [
                {'id': 'a', 'subject': 'Caso', 'message': 'Texto'}
              ]
            });
    expect(find.text('Responder'), findsOneWidget);
    expect(find.textContaining('Tú:'), findsNothing);
  });

  testWidgets('report reason is limited to what the console accepts',
      (t) async {
    await mount(t, const ReportAction(contentType: 'photo', contentRef: 'qa'),
        (_) => {});
    await t.tap(find.text('Reportar'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byType(TextField)).maxLength, 300);
  });

  testWidgets('terms published by the console are readable and accepted',
      (t) async {
    Map? accepted;
    final saved = <bool>[];
    await mount(t, const TermsScreen(), (request) {
      if (request.method == 'POST') {
        accepted = request.data as Map;
        return {'accepted': true};
      }
      return {
        'configured': true,
        'version': 'privacy@1.0.0+terms@1.0.0',
        'url': '',
        'requires_acceptance': accepted == null,
        'documents': [
          {'document': 'terms', 'version': '1.0.0', 'content': 'Texto legal A'},
          {
            'document': 'privacy',
            'version': '1.0.0',
            'content': 'Texto legal B'
          },
        ],
      };
    }, overrides: [
      termsReadPending.overrideWithValue((_) async => null),
      termsWritePending.overrideWithValue((_, pending) async {
        saved.add(pending);
      }),
    ]);
    expect(find.text('Términos de uso · versión 1.0.0'), findsOneWidget);
    expect(find.text('Política de privacidad · versión 1.0.0'), findsOneWidget);
    expect(find.text('Texto legal A'), findsOneWidget);
    expect(find.text('Copiar enlace'), findsNothing);
    await t.ensureVisible(find.byType(CheckboxListTile));
    await t.tap(find.byType(CheckboxListTile));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Aceptar términos'));
    await t.tap(find.text('Aceptar términos'));
    await t.pumpAndSettle();
    expect(accepted, {'version': 'privacy@1.0.0+terms@1.0.0'});
    expect(find.text('Ya aceptaste esta versión.'), findsOneWidget);
    expect(saved, [true, false]);
  });

  testWidgets('console content is hidden when there is nothing published',
      (t) async {
    await mount(
        t, const ConsoleContentButton(kind: 'joke'), (_) => <dynamic>[]);
    expect(find.byType(OutlinedButton), findsNothing);
  });

  testWidgets('console content is hidden when the server has no feed',
      (t) async {
    await mount(t, const ConsoleContentButton(kind: 'news'), (_) => 404);
    expect(find.byType(OutlinedButton), findsNothing);
  });

  testWidgets('published jokes play their audio or use Don Chispa', (t) async {
    final speaker = _Speaker();
    final audio = _Audio();
    final voice = _TeamJokeVoice();
    final narrator = JokeNarrator(voice);
    addTearDown(narrator.dispose);
    final requests = <RequestOptions>[];
    await mount(t, const ConsoleContentButton(kind: 'joke'), (request) {
      requests.add(request);
      return [
        {
          'content_id': '1',
          'title': 'Con audio',
          'body': 'Cuerpo uno',
          'audio_url': 'https://audio.example/uno.mp3'
        },
        {
          'content_id': '2',
          'title': 'Sin audio',
          'body': 'Cuerpo dos',
          'audio_url': ''
        },
      ];
    }, overrides: [
      newsSpeakerProvider.overrideWithValue(speaker),
      jokeNarratorProvider.overrideWithValue(narrator),
      consoleAudioProvider.overrideWithValue(audio),
    ]);
    expect(requests.single.path, '/console-feed/content');
    expect(requests.single.queryParameters, {'kind': 'joke'});
    await t.tap(find.text('Chistes del equipo AgeCare'));
    await t.pumpAndSettle();
    expect(find.text('Cuerpo dos'), findsOneWidget);
    await t.tap(find.byKey(const Key('console-listen-1')));
    await t.pumpAndSettle();
    expect(audio.played, [Uri.parse('https://audio.example/uno.mp3')]);
    expect(speaker.spoken, isEmpty);
    expect(voice.heard, isEmpty);
    await t.tap(find.byKey(const Key('console-listen-2')));
    await t.pumpAndSettle();
    expect(voice.heard, [('Sin audio. Cuerpo dos', JokeDelivery.setup)]);
    expect(speaker.spoken, isEmpty);
    expect(audio.played, [Uri.parse('https://audio.example/uno.mp3')]);
  });

  testWidgets('a news item without audio uses the news voice', (t) async {
    final speaker = _Speaker();
    final audio = _Audio();
    final voice = _TeamJokeVoice();
    final narrator = JokeNarrator(voice);
    addTearDown(narrator.dispose);
    await mount(
        t,
        const ConsoleContentScreen(kind: 'news'),
        (_) => [
              {'content_id': '1', 'title': 'Noticia', 'body': 'Texto'},
            ],
        overrides: [
          newsSpeakerProvider.overrideWithValue(speaker),
          jokeNarratorProvider.overrideWithValue(narrator),
          consoleAudioProvider.overrideWithValue(audio),
        ]);
    await t.tap(find.byKey(const Key('console-listen-1')).hitTestable());
    await t.pumpAndSettle();
    expect(speaker.spoken, ['Noticia. Texto']);
    expect(voice.heard, isEmpty);
    expect(audio.played, isEmpty);
  });

  testWidgets('a failing audio falls back to the phone voice', (t) async {
    final speaker = _Speaker();
    await mount(
        t,
        const ConsoleContentScreen(kind: 'news'),
        (_) => [
              {
                'content_id': '1',
                'title': 'Noticia',
                'body': 'Texto',
                'audio_url': 'https://audio.example/roto.mp3'
              }
            ],
        overrides: [
          newsSpeakerProvider.overrideWithValue(speaker),
          consoleAudioProvider.overrideWithValue(_Audio(works: false)),
        ]);
    await t.tap(find.byKey(const Key('console-listen-1')));
    await t.pumpAndSettle();
    expect(speaker.spoken, ['Noticia. Texto']);
  });

  testWidgets('chiste de consola sin audio usa Don Chispa y pausa de remate',
      (t) async {
    final voice = _TeamJokeVoice();
    final pauses = <Duration>[];
    final narrator = JokeNarrator(voice, pause: (duration) async {
      pauses.add(duration);
    });
    addTearDown(narrator.dispose);
    final news = _Speaker();
    await mount(
        t,
        const ConsoleContentScreen(kind: 'joke'),
        (_) => [
              {
                'content_id': 'chiste-qa',
                'title': 'Chiste ficticio',
                'body': '¿Qué hace un robot? Cuenta tornillos.',
              },
            ],
        overrides: [
          jokeNarratorProvider.overrideWithValue(narrator),
          newsSpeakerProvider.overrideWithValue(news),
          consoleAudioProvider.overrideWithValue(_Audio()),
        ]);
    await t
        .tap(find.byKey(const Key('console-listen-chiste-qa')).hitTestable());
    await t.pumpAndSettle();
    expect(voice.heard, [
      ('¿Qué hace un robot?', JokeDelivery.setup),
      ('Cuenta tornillos.', JokeDelivery.punchline),
    ]);
    expect(pauses, [JokeNarrator.theatricalPause]);
    expect(news.spoken, isEmpty);
  });

  testWidgets('planes muestran solo Gratis y Pro sin depender de consola',
      (t) async {
    var requests = 0;
    await mount(t, const PlansScreen(), (_) {
      requests++;
      return [
        {'plan': 'gold', 'name': 'Dorado', 'price_clp': 12990}
      ];
    });
    expect(requests, 0);
    expect(find.text('Gratis'), findsOneWidget);
    expect(find.text(r'$0'), findsOneWidget);
    expect(find.text('Pro'), findsOneWidget);
    expect(
        find.textContaining(r'$2.990 al mes o $29.990 al año'), findsOneWidget);
    expect(find.text('Dorado'), findsNothing);
    expect(find.textContaining('La app no cobra.'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('articles open only secure store links', (t) async {
    final opener = _Opener();
    await mount(
        t,
        const ProductsScreen(),
        (_) => [
              {
                'id': '1',
                'name': 'Bastón',
                'category': 'Movilidad',
                'image_url': 'https://tienda.example/baston.jpg',
                'price_clp': 9990,
                'external_url': 'https://tienda.example/baston'
              },
              {
                'id': '2',
                'name': 'Sin enlace',
                'external_url': 'http://inseguro.example'
              },
            ],
        overrides: [consoleLinkOpenerProvider.overrideWithValue(opener)]);
    expect(find.text('Movilidad'), findsNWidgets(2));
    expect(find.text('Sin enlace'), findsNothing);
    expect(find.text('Andador plegable con asiento'), findsOneWidget);
    expect(find.text('Oxímetro de pulso'), findsNothing);
    expect(find.text(r'$9.990'), findsOneWidget);
    await t.tap(find.text('Bastón').hitTestable());
    await t.pumpAndSettle();
    expect(find.text('Me interesa'), findsOneWidget);
    await t.ensureVisible(find.text('Ver en la tienda'));
    await t.pumpAndSettle();
    expect(find.text('Ver en la tienda').hitTestable(), findsOneWidget);
    await t.tap(find.text('Ver en la tienda'));
    await t.pumpAndSettle();
    expect(opener.opened, [Uri.parse('https://tienda.example/baston')]);
  });

  testWidgets('el catálogo propio muestra los tres aparatos sin recortar',
      (t) async {
    await mount(t, const ProductsScreen(), (_) => []);
    for (final label in [
      'Andador plegable con asiento',
      'Tensiómetro digital de muñeca',
      'Oxímetro de pulso',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text(r'$15.990'), findsOneWidget);
    final images = t.widgetList<Image>(find.byType(Image));
    expect(images, hasLength(3));
    expect(images.map((image) => image.fit), everyElement(BoxFit.contain));
  });

  test('every review status has an explanation for the caregiver', () {
    for (final status in ['pending', 'approved', 'suspended', 'removed']) {
      expect(reviewStatusMessage(status), isNotNull, reason: status);
    }
    expect(reviewStatusMessage(null), isNull);
  });
}
