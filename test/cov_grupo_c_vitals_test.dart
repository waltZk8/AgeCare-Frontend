import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/core/providers/core_providers.dart';
import 'package:agecare_app/core/router/section_back_scope.dart';
import 'package:agecare_app/core/storage/token_storage.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/vitals/vitals_panel.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _row(String type, num value, String unit,
        {String source = 'simulator', String at = '2026-12-02T12:00:00Z'}) =>
    {
      'type': type,
      'value': value,
      'unit': unit,
      'source': source,
      'measured_at': at,
    };

const _forbidden = ApiException(
    statusCode: 403,
    code: 'FORBIDDEN',
    message: 'Sin permiso para este círculo');
const _unprocessable = ApiException(
    statusCode: 422, code: 'VALIDATION_ERROR', message: 'Lote rechazado');
const _serverDown = ApiException(
    statusCode: 500, code: 'INTERNAL', message: 'El servidor falló');

class _Repo implements VitalsRepository {
  final loads = <(bool, int)>[];
  final ingests = <Map<String, dynamic>>[];
  int memberships = 0;
  final loadResults =
      <FutureOr<Map<String, dynamic>> Function(bool history, int page)>[];
  FutureOr<Map<String, dynamic>> Function(bool history, int page) fallback =
      (_, __) => {'items': [], 'can_simulate': false, 'has_more': false};
  final ingestErrors = <Object>[];
  Object? membershipError;
  Completer<void>? ingestGate;

  @override
  Future<Map<String, dynamic>> load(
      String patient, bool history, int page, CancelToken cancel) async {
    loads.add((history, page));
    final next = loadResults.isEmpty ? fallback : loadResults.removeAt(0);
    return next(history, page);
  }

  @override
  Future<void> ingest(
      String patient, Map<String, dynamic> batch, CancelToken cancel) async {
    ingests.add(jsonDecode(jsonEncode(batch)) as Map<String, dynamic>);
    await ingestGate?.future;
    if (ingestErrors.isNotEmpty) throw ingestErrors.removeAt(0);
  }

  @override
  Future<void> membership(String patient, CancelToken cancel) async {
    memberships++;
    if (membershipError != null) throw membershipError!;
  }
}

class _Adapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  int status = 200;
  Object body = <String, dynamic>{};
  bool legacyVitals = false;
  bool networkFailure = false;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    if (networkFailure) {
      throw DioException(
          requestOptions: options, type: DioExceptionType.connectionError);
    }
    if (legacyVitals && options.path.endsWith('/vitals/summary')) {
      return ResponseBody.fromString('{}', 404, headers: {
        Headers.contentTypeHeader: ['application/json']
      });
    }
    return ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: ['application/json']
    });
  }

  @override
  void close({bool force = false}) {}
}

class _FixtureTokenStorage extends TokenStorage {
  @override
  Future<String?> get accessToken async => 'fixture';
}

class _FixtureSession extends SessionController {
  @override
  Future<SessionUser?> build() async => null;
}

void main() {
  group('ApiVitalsRepository', () {
    late _Adapter adapter;
    late ProviderContainer container;
    late VitalsRepository repo;

    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({});
      final storage = TokenStorage();
      await storage.saveTokens(
          accessToken: 'fixture', refreshToken: 'fixture-r');
      adapter = _Adapter();
      final api = ApiClient(
          tokenStorage: storage,
          dioClient: Dio(BaseOptions(baseUrl: 'https://qa.invalid/api/v1'))
            ..httpClientAdapter = adapter);
      container = ProviderContainer(
          overrides: [apiClientProvider.overrideWithValue(api)]);
      repo = container.read(vitalsRepositoryProvider);
      addTearDown(() {
        container.dispose();
        api.dispose();
      });
    });

    test('summary 404 usa las tarjetas actuales a través de latest', () async {
      adapter.legacyVitals = true;
      final denied = <String>[];
      final sub =
          container.read(apiClientProvider).circleDenied.listen(denied.add);
      addTearDown(sub.cancel);
      adapter.body = {'items': [], 'has_more': false};
      final data = await repo.load('pac-1', false, 1, CancelToken());
      expect(data['has_more'], false);
      expect(adapter.requests.first.path, '/patients/pac-1/vitals/summary');
      expect(adapter.requests.first.queryParameters, {'days': 7});
      expect(adapter.requests, hasLength(2));
      final request = adapter.requests.last;
      expect(request.method, 'GET');
      expect(request.path, '/patients/pac-1/vitals/latest');
      expect(request.queryParameters, {'page': 1});
      expect(denied, isEmpty);
    });

    test('el resumen disponible se pide directamente', () async {
      adapter.body = {'items': [], 'summary': <String, dynamic>{}};
      final data = await repo.load('pac-1', false, 1, CancelToken());
      expect(data['summary'], isEmpty);
      expect(adapter.requests.single.path, '/patients/pac-1/vitals/summary');
    });

    test('un 403 del resumen conserva la señal de pérdida de acceso', () async {
      final denied = container.read(apiClientProvider).circleDenied.first;
      adapter.status = 403;
      await expectLater(
          repo.load('pac-1', false, 1, CancelToken()),
          throwsA(isA<ApiException>()
              .having((error) => error.statusCode, 'HTTP', 403)));
      expect(await denied, 'pac-1');
      expect(adapter.requests.single.path, '/patients/pac-1/vitals/summary');
    });

    testWidgets('un 404 del resumen conserva una lectura en su tarjeta actual',
        (t) async {
      adapter.legacyVitals = true;
      adapter.body = {
        'items': [
          _row('heart_rate', 80, 'bpm', source: 'manual')
            ..['out_of_range'] = true,
        ]
      };
      final api = ApiClient(
        tokenStorage: _FixtureTokenStorage(),
        dioClient: Dio(BaseOptions(baseUrl: 'https://qa.invalid/api/v1'))
          ..httpClientAdapter = adapter,
      );
      addTearDown(api.dispose);
      await t.pumpWidget(ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          sessionProvider.overrideWith(_FixtureSession.new),
        ],
        child: MaterialApp(
            home: Scaffold(
                body: VitalsPanel(
          patientId: 'pac-1',
          onAccessLost: () => fail('Acceso vigente'),
          onDraftChanged: (_) {},
        ))),
      ));
      await t.pumpAndSettle();
      expect(find.text('80 lpm'), findsOneWidget);
      expect(find.text('Origen: entrada manual. Sin verificación clínica.'),
          findsOneWidget);
      expect(find.text('Fuera de rango'), findsOneWidget);
      expect(adapter.requests.map((r) => r.path), [
        '/patients/pac-1/vitals/summary',
        '/patients/pac-1/vitals/latest',
      ]);
    });

    test('el historial usa el endpoint completo y la página pedida', () async {
      adapter.body = {'items': [], 'has_more': true};
      final data = await repo.load('pac-1', true, 3, CancelToken());
      expect(data['has_more'], true);
      final request = adapter.requests.single;
      expect(request.path, '/patients/pac-1/vitals');
      expect(request.queryParameters, {'page': 3});
    });

    test('el lote simulado se publica en vitals/batch con su contenido',
        () async {
      final batch = {
        'source': 'simulator',
        'readings': [_row('steps', 1000, 'pasos')]
      };
      await repo.ingest('pac-1', batch, CancelToken());
      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/patients/pac-1/vitals/batch');
      expect(request.data, batch);
    });

    test('la comprobación de membresía consulta al paciente', () async {
      await repo.membership('pac-1', CancelToken());
      expect(adapter.requests.single.method, 'GET');
      expect(adapter.requests.single.path, '/patients/pac-1');
    });

    test('un error del servidor llega como ApiException con su mensaje',
        () async {
      adapter
        ..status = 403
        ..body = {
          'error': {'code': 'FORBIDDEN', 'message': 'Sin acceso al círculo'}
        };
      await expectLater(
          repo.load('pac-1', false, 1, CancelToken()),
          throwsA(isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 403)
              .having((e) => e.message, 'message', 'Sin acceso al círculo')));
      await expectLater(repo.ingest('pac-1', {}, CancelToken()),
          throwsA(isA<ApiException>()));
      await expectLater(repo.membership('pac-1', CancelToken()),
          throwsA(isA<ApiException>()));
    });

    test('sin conexión se traduce a error de red', () async {
      adapter.networkFailure = true;
      await expectLater(
          repo.load('pac-1', false, 1, CancelToken()),
          throwsA(isA<ApiException>()
              .having((e) => e.code, 'code', 'NETWORK_ERROR')));
    });
  });

  group('VitalsPanel', () {
    late _Repo repo;
    late int lost;
    late List<bool> drafts;
    late SectionBackController back;

    Future<void> mount(WidgetTester t, {bool settle = true}) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(800, 2400);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      lost = 0;
      drafts = [];
      back = SectionBackController();
      await t.pumpWidget(ProviderScope(
          overrides: [vitalsRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
              home: SectionBackScope(
                  controller: back,
                  child: Scaffold(
                      body: VitalsPanel(
                          patientId: 'qa',
                          onAccessLost: () => lost++,
                          onDraftChanged: drafts.add))))));
      if (settle) await t.pumpAndSettle();
    }

    setUp(() => repo = _Repo());

    Finder key(String k) => find.byKey(Key(k));

    testWidgets('muestra el estado vacío y la procedencia simulada', (t) async {
      await mount(t);
      expect(find.text('Monitoreo de prueba'), findsOneWidget);
      expect(key('vitals-empty'), findsOneWidget);
      expect(find.textContaining('SIMULACIÓN'), findsOneWidget);
      expect(find.text('Reintentar'), findsNothing);
      expect(repo.loads, [(false, 1)]);
    });

    testWidgets('mientras carga bloquea acciones y luego las habilita',
        (t) async {
      final gate = Completer<Map<String, dynamic>>();
      repo.loadResults.add((_, __) => gate.future);
      await mount(t, settle: false);
      await t.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(t.widget<IconButton>(key('vitals-refresh')).onPressed, isNull);
      expect(t.widget<TextButton>(key('vitals-history')).onPressed, isNull);
      expect(key('vitals-empty'), findsNothing);
      gate.complete({'items': [], 'has_more': false});
      await t.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(t.widget<IconButton>(key('vitals-refresh')).onPressed, isNotNull);
    });

    testWidgets('cada medición se rotula según su tipo y su origen', (t) async {
      repo.fallback = (_, __) => {
            'items': [
              _row('heart_rate', 72, 'bpm', source: 'wearable'),
              _row('spo2', 98, '%', source: 'manual'),
              _row('steps', 1200, 'pasos'),
              _row('temperature', 36.5, '°C'),
            ],
            'can_simulate': false,
            'has_more': false
          };
      await mount(t);
      expect(find.text('Ritmo cardíaco'), findsOneWidget);
      expect(find.text('Saturación de oxígeno'), findsOneWidget);
      expect(find.text('Pasos'), findsOneWidget);
      expect(find.text('Medición (temperature)'), findsOneWidget);
      expect(find.text('72 lpm'), findsOneWidget);
      expect(find.text('1200 pasos'), findsOneWidget);
      expect(find.text('Origen: reloj. Sin verificación clínica.'),
          findsOneWidget);
      expect(find.text('Origen: entrada manual. Sin verificación clínica.'),
          findsOneWidget);
      expect(find.text('Origen: simulador. Sin verificación clínica.'),
          findsNWidgets(2));
      expect(find.textContaining('Hora del teléfono:'), findsNWidgets(4));
      expect(
          find.textContaining(
              'Entradas manuales o de reloj sin validación clínica'),
          findsOneWidget);
      expect(find.textContaining('SIMULACIÓN'), findsNothing);
      expect(key('vitals-empty'), findsNothing);
    });

    testWidgets(
        'actualizar vuelve a consultar y volver al primer plano también',
        (t) async {
      await mount(t);
      await t.tap(key('vitals-refresh'));
      await t.pumpAndSettle();
      expect(repo.loads, hasLength(2));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(repo.loads, hasLength(3));
    });

    testWidgets('el historial dibuja barras por serie en orden de registro',
        (t) async {
      repo.fallback = (history, _) => history
          ? {
              'items': [
                _row('heart_rate', 80, 'bpm'),
                _row('heart_rate', 70, 'bpm'),
                _row('heart_rate', 75, 'bpm'),
                _row('spo2', 97, '%'),
                {...(_row('steps', 0, 'pasos')), 'value': 'n/d'},
                _row('steps', 500, 'pasos'),
                _row('steps', 500, 'pasos'),
              ],
              'can_simulate': false,
              'has_more': false
            }
          : {'items': [], 'can_simulate': false, 'has_more': false};
      await mount(t);
      expect(find.textContaining(' · '), findsNothing);
      await t.tap(key('vitals-history'));
      await t.pumpAndSettle();
      expect(repo.loads.last, (true, 1));
      // Dos series con al menos dos muestras; la de SpO2 solo tiene una.
      expect(find.text('Ritmo cardíaco · lpm'), findsOneWidget);
      expect(find.text('Pasos · pasos'), findsOneWidget);
      expect(find.text('Saturación de oxígeno · %'), findsNothing);
      expect(find.text('Muestras de esta página, de izquierda a derecha.'),
          findsNWidgets(2));
      final bars = t
          .widgetList<Tooltip>(find.byType(Tooltip))
          .where((w) => w.message?.endsWith(' lpm') ?? false)
          .map((w) => w.message)
          .toList();
      // Llegan del más nuevo al más antiguo y se dibujan al revés.
      expect(bars, ['75 lpm', '70 lpm', '80 lpm']);
      final heartBars = find.byWidgetPredicate(
          (w) => w is Tooltip && (w.message?.endsWith(' lpm') ?? false));
      double heightOf(int i) => t
          .getSize(find.descendant(
              of: heartBars.at(i), matching: find.byType(Container)))
          .height;
      expect([heightOf(0), heightOf(1), heightOf(2)], [36, 8, 64]);
      final stepBars = find.byWidgetPredicate(
          (w) => w is Tooltip && (w.message?.contains('pasos') ?? false));
      expect(stepBars, findsNWidgets(2));
      expect(
          t
              .getSize(find.descendant(
                  of: stepBars.first, matching: find.byType(Container)))
              .height,
          36);
      expect(find.text('Todavía no hay muestras.'), findsNothing);
    });

    testWidgets('la paginación del historial avanza, retrocede y se bloquea',
        (t) async {
      repo.fallback = (history, page) => {
            'items': [_row('steps', 100.0 * page, 'pasos')],
            'can_simulate': false,
            'has_more': page < 2
          };
      await mount(t);
      expect(find.text('Siguiente'), findsNothing);
      await t.tap(key('vitals-history'));
      await t.pumpAndSettle();
      expect(find.text('Página 1'), findsOneWidget);
      expect(
          t
              .widget<TextButton>(find.widgetWithText(TextButton, 'Anterior'))
              .onPressed,
          isNull);
      await t.tap(find.text('Siguiente'));
      await t.pumpAndSettle();
      expect(repo.loads.last, (true, 2));
      expect(find.text('Página 2'), findsOneWidget);
      expect(
          t
              .widget<TextButton>(find.widgetWithText(TextButton, 'Siguiente'))
              .onPressed,
          isNull);
      await t.tap(find.text('Anterior'));
      await t.pumpAndSettle();
      expect(repo.loads.last, (true, 1));
      expect(find.text('Página 1'), findsOneWidget);
    });

    testWidgets('atrás desde el historial vuelve a las últimas muestras',
        (t) async {
      await mount(t);
      expect(await back.handle(), isFalse);
      await t.tap(key('vitals-history'));
      await t.pumpAndSettle();
      expect(repo.loads.last, (true, 1));
      // Pulsar de nuevo el mismo modo no vuelve a consultar.
      final calls = repo.loads.length;
      await t.tap(key('vitals-history'));
      await t.pumpAndSettle();
      expect(repo.loads, hasLength(calls));
      expect(await back.handle(), isTrue);
      await t.pumpAndSettle();
      expect(repo.loads.last, (false, 1));
      expect(await back.handle(), isFalse);
    });

    testWidgets('Últimas muestras desde el historial recupera la vista inicial',
        (t) async {
      await mount(t);
      await t.tap(key('vitals-history'));
      await t.pumpAndSettle();
      await t.tap(key('vitals-latest'));
      await t.pumpAndSettle();
      expect(repo.loads.last, (false, 1));
    });

    testWidgets('un error del servidor se informa y Reintentar recupera',
        (t) async {
      repo.loadResults.add((_, __) => throw _serverDown);
      await mount(t);
      expect(find.text('El servidor falló'), findsOneWidget);
      expect(key('vitals-empty'), findsNothing);
      await t.tap(find.text('Reintentar'));
      await t.pumpAndSettle();
      expect(find.text('El servidor falló'), findsOneWidget);
      expect(key('vitals-empty'), findsOneWidget);
      expect(find.text('Reintentar'), findsNothing);
    });

    testWidgets('un fallo desconocido usa un mensaje de conexión genérico',
        (t) async {
      repo.loadResults.add((_, __) => throw StateError('socket'));
      await mount(t);
      expect(
          find.text(
              'No pudimos completar la consulta. Reintenta con conexión.'),
          findsOneWidget);
      expect(lost, 0);
    });

    testWidgets('403 con membresía vigente indica módulo no disponible',
        (t) async {
      repo.loadResults.add((_, __) => throw _forbidden);
      await mount(t);
      expect(repo.memberships, 1);
      expect(
          find.text(
              'El módulo no está disponible en este servidor o no tienes permiso.'),
          findsOneWidget);
      expect(lost, 0);
      expect(find.text('Reintentar'), findsOneWidget);
    });

    testWidgets('si la membresía ya no existe avisa la pérdida y se congela',
        (t) async {
      repo.loadResults.add((_, __) => throw _forbidden);
      repo.membershipError = const ApiException(
          statusCode: 404, code: 'NOT_FOUND', message: 'No existe');
      await mount(t);
      expect(lost, 1);
      expect(drafts, [false]);
      await t.tap(key('vitals-refresh'));
      await t.pumpAndSettle();
      await t.tap(find.text('Reintentar'));
      await t.pumpAndSettle();
      expect(repo.loads, hasLength(1));
    });

    testWidgets('si no se puede comprobar la membresía pide reintentar',
        (t) async {
      repo.loadResults.add((_, __) => throw _forbidden);
      repo.membershipError = ApiException.network();
      await mount(t);
      expect(lost, 0);
      expect(
          find.text('No pudimos comprobar el acceso. Reintenta con conexión.'),
          findsOneWidget);
    });

    group('muestras de prueba', () {
      setUp(() => repo.fallback =
          (_, __) => {'items': [], 'can_simulate': true, 'has_more': false});

      testWidgets('generan 12 lecturas con valores y marcas de tiempo propios',
          (t) async {
        await mount(t);
        expect(find.text('Generar muestras de prueba'), findsOneWidget);
        await t.tap(key('vitals-simulate'));
        await t.pumpAndSettle();
        final batch = repo.ingests.single;
        expect(batch['source'], 'simulator');
        final readings =
            (batch['readings'] as List).cast<Map<String, dynamic>>();
        expect(readings, hasLength(12));
        expect(readings.map((r) => r['client_id']).toSet(), hasLength(12));
        expect(
            readings
                .where((r) => r['type'] == 'heart_rate')
                .map((r) => r['value']),
            [72, 73, 74, 75]);
        expect(
            readings.where((r) => r['type'] == 'spo2').map((r) => r['value']),
            everyElement(98));
        expect(
            readings.where((r) => r['type'] == 'steps').map((r) => r['value']),
            [1000, 1050, 1100, 1150]);
        final times = readings
            .map((r) => DateTime.parse(r['measured_at'] as String))
            .toList();
        expect(times.every((d) => d.isUtc), isTrue);
        expect(times.first.isBefore(times.last), isTrue);
        expect(drafts, [true, false]);
        expect(
            find.text(
                'Muestras de prueba recibidas. No son mediciones de una persona.'),
            findsOneWidget);
        // Después de enviar se consulta de nuevo el servidor.
        expect(repo.loads, hasLength(2));
      });

      testWidgets('un lote rechazado se descarta y el siguiente es nuevo',
          (t) async {
        repo.ingestErrors.add(_unprocessable);
        await mount(t);
        await t.tap(key('vitals-simulate'));
        await t.pumpAndSettle();
        expect(find.text('Lote rechazado'), findsOneWidget);
        expect(find.text('Generar muestras de prueba'), findsOneWidget);
        expect(find.text('Reintentar el mismo lote'), findsNothing);
        expect(drafts, [true, false]);
        await t.tap(key('vitals-simulate'));
        await t.pumpAndSettle();
        expect(repo.ingests, hasLength(2));
        final ids = repo.ingests
            .map((b) => (b['readings'] as List).first['client_id'])
            .toSet();
        expect(ids, hasLength(2));
      });

      testWidgets('sin red conserva el lote y lo reintenta idéntico',
          (t) async {
        repo.ingestErrors.add(ApiException.network());
        await mount(t);
        await t.tap(key('vitals-simulate'));
        await t.pumpAndSettle();
        expect(find.text('Reintentar el mismo lote'), findsOneWidget);
        expect(
            find.text(
                'No pudimos confirmar la ingesta. Reintenta el mismo lote para evitar duplicados.'),
            findsOneWidget);
        expect(drafts, [true]);
        await t.tap(key('vitals-simulate'));
        await t.pumpAndSettle();
        expect(repo.ingests, hasLength(2));
        expect(repo.ingests.first, repo.ingests.last);
        expect(drafts, [true, true, false]);
        expect(find.text('Generar muestras de prueba'), findsOneWidget);
      });

      testWidgets('mientras envía no admite una segunda pulsación', (t) async {
        repo.ingestGate = Completer<void>();
        await mount(t);
        await t.tap(key('vitals-simulate'));
        await t.pump();
        expect(
            t.widget<ElevatedButton>(key('vitals-simulate')).onPressed, isNull);
        repo.ingestGate!.complete();
        await t.pumpAndSettle();
        expect(repo.ingests, hasLength(1));
      });

      testWidgets('si pierde el acceso al enviar avisa y no vuelve a consultar',
          (t) async {
        repo.ingestErrors.add(_forbidden);
        repo.membershipError = _forbidden;
        await mount(t);
        await t.tap(key('vitals-simulate'));
        await t.pumpAndSettle();
        expect(lost, 1);
        expect(repo.loads, hasLength(1));
        expect(key('vitals-simulate'), findsNothing);
      });

      testWidgets('un 403 con membresía vigente oculta la simulación y recarga',
          (t) async {
        repo.ingestErrors.add(_forbidden);
        repo.loadResults
          ..add((_, __) => {'items': [], 'can_simulate': true})
          ..add((_, __) => {'items': [], 'can_simulate': false});
        await mount(t);
        await t.tap(key('vitals-simulate'));
        await t.pumpAndSettle();
        expect(lost, 0);
        expect(repo.loads, hasLength(2));
        expect(key('vitals-simulate'), findsNothing);
      });
    });

    testWidgets(
        'el historial no ofrece simulación aunque el servidor la permita',
        (t) async {
      repo.fallback =
          (_, __) => {'items': [], 'can_simulate': true, 'has_more': false};
      await mount(t);
      expect(key('vitals-simulate'), findsOneWidget);
      await t.tap(key('vitals-history'));
      await t.pumpAndSettle();
      expect(key('vitals-simulate'), findsNothing);
    });

    testWidgets('una respuesta tardía tras cerrar el panel se ignora',
        (t) async {
      final gate = Completer<Map<String, dynamic>>();
      repo.loadResults.add((_, __) => gate.future);
      await mount(t, settle: false);
      await t.pump();
      await t.pumpWidget(const SizedBox.shrink());
      gate.complete({
        'items': [_row('steps', 10, 'pasos')],
        'can_simulate': true
      });
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  });
}
