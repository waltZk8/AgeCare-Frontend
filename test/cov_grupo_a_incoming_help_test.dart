import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/providers/core_providers.dart';
import 'package:agecare_app/core/reminders/incoming_help.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

final _ticket = 't' * 24;

/// Cliente HTTP que reenvía a un servidor local lo que la app envía a la API.
class _Redirect extends HttpOverrides {
  _Redirect(this.port);
  final int port;
  @override
  HttpClient createHttpClient(SecurityContext? context) => _RedirectClient(
      HttpOverrides.runWithHttpOverrides(
          () => HttpClient(context: context), _Plain()),
      port);
}

class _Plain extends HttpOverrides {}

class _RedirectClient implements HttpClient {
  _RedirectClient(this.inner, this.port);
  final HttpClient inner;
  final int port;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) => inner.openUrl(
      method, url.replace(scheme: 'http', host: '127.0.0.1', port: port));
  @override
  Duration? connectionTimeout;
  @override
  Duration get idleTimeout => inner.idleTimeout;
  @override
  set idleTimeout(Duration value) => inner.idleTimeout = value;
  @override
  void close({bool force = false}) => inner.close(force: force);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Adaptador de Dio que responde con lo que indique [reply].
class _Adapter implements HttpClientAdapter {
  _Adapter(this.reply);
  final (int, Object) Function(RequestOptions options) reply;
  final requests = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    final (status, body) = reply(options);
    return ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: ['application/json']
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = AndroidIncomingHelp.channel;
  final calls = <MethodCall>[];
  Object? Function(MethodCall call) native = (_) => null;

  setUp(() {
    calls.clear();
    native = (_) => null;
    FlutterSecureStorage.setMockInitialValues({});
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'tryLock') return true;
      return native(call);
    });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
    HttpOverrides.global = null;
  });

  group('AndroidIncomingHelp', () {
    test('permitted consulta al sistema y trata la ausencia como "no"',
        () async {
      native = (call) => call.method == 'helpPermitted' ? true : null;
      expect(await AndroidIncomingHelp.permitted(), isTrue);
      native = (_) => null;
      expect(await AndroidIncomingHelp.permitted(), isFalse);
    });

    test('permitted es falso sin consultar al sistema fuera de Android',
        () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(await AndroidIncomingHelp.permitted(), isFalse);
      expect(calls, isEmpty);
    });

    test('offer envía identificador, vencimiento y paciente opcional',
        () async {
      native = (_) => true;
      final until = DateTime.utc(2026, 12, 3, 15);
      expect(await AndroidIncomingHelp.offer('ayuda-1', until), isTrue);
      expect(calls.single.method, 'offerHelp');
      expect(calls.single.arguments, {
        'id': 'ayuda-1',
        'expires': until.millisecondsSinceEpoch,
        'test': false,
      });

      calls.clear();
      native = (_) => null;
      expect(
          await AndroidIncomingHelp.offer('ayuda-2', until,
              test: true, patient: 'pac-9'),
          isFalse);
      expect(calls.single.arguments, {
        'id': 'ayuda-2',
        'expires': until.millisecondsSinceEpoch,
        'test': true,
        'patient': 'pac-9',
      });
    });

    test('tryLocal ofrece una ayuda de prueba que vence en un minuto',
        () async {
      native = (_) => true;
      final before = DateTime.now();
      expect(await AndroidIncomingHelp.tryLocal(), isTrue);
      final after = DateTime.now();
      final args = calls.single.arguments as Map;
      expect(args['test'], isTrue);
      expect(args.containsKey('patient'), isFalse);
      expect(
          args['id'] as String,
          matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-'
              r'[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
      final expires =
          DateTime.fromMillisecondsSinceEpoch(args['expires'] as int);
      expect(
          expires.isBefore(before.add(const Duration(seconds: 59))), isFalse);
      expect(expires.isAfter(after.add(const Duration(seconds: 61))), isFalse);
    });

    test('tryLocal no ofrece nada fuera de Android', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(await AndroidIncomingHelp.tryLocal(), isFalse);
      expect(calls, isEmpty);
    });

    test('takeTap devuelve el paciente tocado o null', () async {
      native = (call) => call.method == 'takeHelpTap' ? 'ayuda-7' : null;
      expect(await AndroidIncomingHelp.takeTap(), 'ayuda-7');
      native = (_) => null;
      expect(await AndroidIncomingHelp.takeTap(), isNull);
    });

    // Estas tres dependen del sistema donde corre la prueba, no de la
    // plataforma simulada, de modo que en un equipo de escritorio no actúan.
    test('patient, resolve y clear no usan el canal si el equipo no es Android',
        () async {
      if (!kIsWeb && Platform.isAndroid) return;
      expect(await AndroidIncomingHelp.patient('ayuda-1'), isNull);
      await AndroidIncomingHelp.resolve('ayuda-1');
      await AndroidIncomingHelp.clear();
      expect(calls, isEmpty);
    });
  });

  group('receiveHelpRing', () {
    late HttpServer server;
    final received = <Map<String, dynamic>>[];
    var status = 200;
    late Map<String, dynamic> Function() answer;

    Map<String, dynamic> row({
      String owner = 'dueño',
      Duration validFor = const Duration(minutes: 3),
      bool simulation = false,
      String? patient = 'pac-1',
    }) =>
        {
          'id': 'ayuda-42',
          'owner': owner,
          'expires_at': DateTime.now().add(validFor).toUtc().toIso8601String(),
          'simulation': simulation,
          'patient_id': patient,
        };

    setUp(() async {
      received.clear();
      status = 200;
      answer = row;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final text = await utf8.decoder.bind(request).join();
        received.add({
          'path': request.uri.path,
          'body': jsonDecode(text),
        });
        request.response
          ..statusCode = status
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(answer()));
        await request.response.close();
      });
      HttpOverrides.global = _Redirect(server.port);
    });

    tearDown(() => server.close(force: true));

    List<MethodCall> offers() =>
        calls.where((c) => c.method == 'offerHelp').toList();

    test('con un aviso válido del dueño actual ofrece la ayuda al sistema',
        () async {
      native = (call) => call.method == 'offerHelp' ? true : null;
      var reads = 0;
      await receiveHelpRing({'ticket': _ticket}, () async {
        reads++;
        return 'dueño';
      });
      expect(received.single['path'], '/api/v1/help-alerts/ring/validate');
      expect(received.single['body'], {'ticket': _ticket});
      expect(reads, 2,
          reason: 'se confirma el dueño antes y dentro del candado');
      final offer = offers().single.arguments as Map;
      expect(offer['id'], 'ayuda-42');
      expect(offer['test'], isFalse);
      expect(offer['patient'], 'pac-1');
      expect(
          DateTime.fromMillisecondsSinceEpoch(offer['expires'] as int)
              .isAfter(DateTime.now()),
          isTrue);
      expect(calls.first.method, 'tryLock');
      expect(calls.last.method, 'unlock');
    });

    test('una simulación se ofrece como prueba y sin paciente', () async {
      answer = () => row(simulation: true, patient: null);
      await receiveHelpRing({'ticket': _ticket}, () async => 'dueño');
      final offer = offers().single.arguments as Map;
      expect(offer['test'], isTrue);
      expect(offer.containsKey('patient'), isFalse);
    });

    test('no consulta al servidor si no hay dueño en el dispositivo', () async {
      await receiveHelpRing({'ticket': _ticket}, () async => null);
      expect(received, isEmpty);
      expect(offers(), isEmpty);
    });

    test('ignora un aviso que pertenece a otra cuenta', () async {
      answer = () => row(owner: 'otra-cuenta');
      await receiveHelpRing({'ticket': _ticket}, () async => 'dueño');
      expect(received, hasLength(1));
      expect(offers(), isEmpty);
    });

    test('ignora un aviso ya vencido', () async {
      answer = () => row(validFor: const Duration(seconds: -5));
      await receiveHelpRing({'ticket': _ticket}, () async => 'dueño');
      expect(received, hasLength(1));
      expect(offers(), isEmpty);
    });

    test('ignora un aviso sin fecha de vencimiento legible', () async {
      answer = () => {...row(), 'expires_at': 'mañana'};
      await receiveHelpRing({'ticket': _ticket}, () async => 'dueño');
      expect(received, hasLength(1));
      expect(offers(), isEmpty);
    });

    test('si la cuenta cambia mientras se espera el candado no ofrece nada',
        () async {
      final owners = ['dueño', 'otro'];
      await receiveHelpRing(
          {'ticket': _ticket}, () async => owners.removeAt(0));
      expect(received, hasLength(1));
      expect(offers(), isEmpty);
      expect(calls.last.method, 'unlock');
    });

    test('un error del servidor se absorbe sin ofrecer ayuda', () async {
      status = 500;
      await receiveHelpRing({'ticket': _ticket}, () async => 'dueño');
      expect(received, hasLength(1));
      expect(offers(), isEmpty);
    });

    test('un fallo al leer el dueño se absorbe', () async {
      await receiveHelpRing(
          {'ticket': _ticket}, () async => throw StateError('sin acceso'));
      expect(received, isEmpty);
    });

    for (final ticket in [
      null,
      42,
      '',
      't' * 19,
      't' * 401,
    ]) {
      test(
          'descarta sin llamar al servidor un ticket inválido (${ticket.runtimeType} '
          '${ticket is String ? ticket.length : ticket})', () async {
        var reads = 0;
        await receiveHelpRing({'ticket': ticket}, () async {
          reads++;
          return 'dueño';
        });
        expect(reads, 0);
        expect(received, isEmpty);
      });
    }

    test('acepta tickets en los límites de 20 y 400 caracteres', () async {
      await receiveHelpRing({'ticket': 't' * 20}, () async => 'dueño');
      await receiveHelpRing({'ticket': 't' * 400}, () async => 'dueño');
      expect(received, hasLength(2));
    });

    test('fuera de Android no hace nada', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await receiveHelpRing({'ticket': _ticket}, () async => 'dueño');
      expect(received, isEmpty);
      expect(calls, isEmpty);
    });
  });

  group('HelpState', () {
    test('lee todos los campos de la respuesta', () {
      final state = HelpState.fromJson({
        'state': 'attended',
        'attended_by': 'Persona QA',
        'devices_accepted': 3,
        'by_me': true,
        'patient_id': 'pac-1',
        'response_until': '2026-12-03T15:00:00Z',
        'can_respond': false,
        'simulation': true,
      });
      expect(state.state, 'attended');
      expect(state.name, 'Persona QA');
      expect(state.devices, 3);
      expect(state.byMe, isTrue);
      expect(state.patient, 'pac-1');
      expect(state.responseUntil, DateTime.utc(2026, 12, 3, 15));
      expect(state.canRespond, isFalse);
      expect(state.simulation, isTrue);
    });

    test('los campos ausentes toman valores prudentes', () {
      final state = HelpState.fromJson({
        'state': 'pending',
        'devices_accepted': 0,
      });
      expect(state.name, isNull);
      expect(state.byMe, isFalse);
      expect(state.patient, isNull);
      expect(state.responseUntil, isNull);
      expect(state.canRespond, isFalse);
      expect(state.simulation, isFalse);
    });

    test('un valor distinto de true no cuenta como verdadero', () {
      final state = HelpState.fromJson({
        'state': 'pending',
        'devices_accepted': 1,
        'by_me': 'true',
        'can_respond': 1,
        'simulation': 'yes',
        'response_until': 'no es fecha',
      });
      expect(state.byMe, isFalse);
      expect(state.canRespond, isFalse);
      expect(state.simulation, isFalse);
      expect(state.responseUntil, isNull);
    });

    test('el constructor permite responder por defecto', () {
      const state = HelpState('pending', null, 1, false);
      expect(state.canRespond, isTrue);
      expect(state.simulation, isFalse);
    });
  });

  group('withHelpTimeout', () {
    testWidgets('devuelve el resultado de la acción y libera el temporizador',
        (tester) async {
      // testWidgets falla si queda un temporizador pendiente al terminar.
      expect(await withHelpTimeout((cancel) async => 7), 7);
    });

    testWidgets('cancela la solicitud a los 6 segundos y no antes',
        (tester) async {
      late CancelToken token;
      final gate = Completer<void>();
      final done = withHelpTimeout((cancel) {
        token = cancel;
        return gate.future;
      });
      await tester.pump(const Duration(seconds: 5, milliseconds: 900));
      expect(token.isCancelled, isFalse);
      await tester.pump(const Duration(milliseconds: 200));
      expect(token.isCancelled, isTrue);
      gate.complete();
      await done;
    });

    testWidgets('un error de la acción se propaga y libera el temporizador',
        (tester) async {
      await expectLater(
          withHelpTimeout<int>((cancel) async => throw StateError('falló')),
          throwsStateError);
    });
  });
  group('helpEligibilityProvider', () {
    ProviderContainer containerFor(_Adapter adapter) {
      final dio = Dio(BaseOptions(baseUrl: 'http://api.invalid/api/v1'))
        ..httpClientAdapter = adapter;
      final container = ProviderContainer(overrides: [
        apiClientProvider.overrideWith((ref) {
          final client = ApiClient(dioClient: dio);
          ref.onDispose(client.dispose);
          return client;
        }),
      ]);
      addTearDown(container.dispose);
      return container;
    }

    test('pide la configuración con help_alerts y lee help_eligible', () async {
      final adapter = _Adapter((_) => (200, {'help_eligible': true}));
      final container = containerFor(adapter);
      expect(await container.read(helpEligibilityProvider.future), isTrue);
      final sent = adapter.requests.single;
      expect(sent.path, '/notifications/push/config');
      expect(sent.queryParameters, {'help_alerts': true});
    });

    test('si el servidor no lo marca elegible devuelve falso', () async {
      for (final body in [
        {'help_eligible': false},
        {'help_eligible': 'true'},
        <String, dynamic>{},
      ]) {
        final container = containerFor(_Adapter((_) => (200, body)));
        expect(await container.read(helpEligibilityProvider.future), isFalse,
            reason: '$body');
      }
    });
  });
}
