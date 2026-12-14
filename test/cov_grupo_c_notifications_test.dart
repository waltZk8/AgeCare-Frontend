import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/core/providers/core_providers.dart';
import 'package:agecare_app/core/storage/token_storage.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/console/console_flags.dart';
import 'package:agecare_app/features/notifications/notifications_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const _patient = '00000000-0000-0000-0000-0000000000a1';
const _helpKey = 'help:11111111-2222-3333-4444-555555555555';
const _helpId = '11111111-2222-3333-4444-555555555555';

Map<String, dynamic> _notice(String key,
        {String? title,
        bool read = false,
        String? view,
        String? name,
        String? patient,
        bool help = false}) =>
    {
      'key': key,
      if (title != null) 'title': title,
      'read': read,
      if (view != null) 'view': view,
      if (help) 'help_response': true,
      if (patient != null || name != null)
        'patient_context': {
          if (patient != null) 'patient_id': patient,
          if (name != null) 'full_name': name,
        },
    };

class _Repo implements NoticesRepository {
  List<Object?> items = [];
  String scope = 'Avisos de tus círculos';
  Object? loadError;
  Completer<void>? loadGate;
  Future<void> Function(String key)? onRead;
  int loads = 0;
  final reads = <String>[];
  int bulkReads = 0;

  @override
  Future<void> markAll(CancelToken cancel) async => bulkReads++;

  @override
  Future<Map<String, dynamic>> load(CancelToken cancel) async {
    loads++;
    await loadGate?.future;
    if (loadError != null) throw loadError!;
    return {'items': items, 'unread': 0, 'scope': scope};
  }

  @override
  Future<void> markRead(String key, CancelToken cancel) async {
    reads.add(key);
    await onRead?.call(key);
  }
}

class _Session extends SessionController {
  @override
  Future<SessionUser?> build() async => const SessionUser(
      id: 'qa-1',
      fullName: 'Persona ficticia',
      email: 'qa@example.com',
      profile: RoleType.family,
      emailVerified: true);

  @override
  Future<void> logout() async => state = const AsyncData(null);
}

class _NoSession extends SessionController {
  @override
  Future<SessionUser?> build() async => null;
}

class _Adapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  int status = 200;
  Object body = <String, dynamic>{};
  bool networkFailure = false;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    if (networkFailure) {
      throw DioException(
          requestOptions: options, type: DioExceptionType.connectionError);
    }
    return ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: ['application/json']
    });
  }

  @override
  void close({bool force = false}) {}
}

Widget _page(String text) => Scaffold(body: Text(text));

void main() {
  group('noticeDestination', () {
    test('una respuesta de ayuda lleva al aviso con el círculo como consulta',
        () {
      expect(
          noticeDestination(_notice(_helpKey, help: true, patient: _patient)),
          '/help/respond/$_helpId?circle=$_patient');
    });

    test('Médico puede responder a ayuda sin obtener acceso al chat', () {
      final context = {'patient_id': _patient, 'role': 'doctor'};
      for (final view in ['chat', 'help']) {
        expect(
          noticeDestination({
            ..._notice(_helpKey, view: view, help: true),
            'patient_context': context,
          }),
          '/help/respond/$_helpId?circle=$_patient',
        );
      }
      expect(
        noticeDestination({
          ..._notice('chat:$_helpId', view: 'chat'),
          'patient_context': context,
        }),
        isNull,
      );
    });

    test('sin círculo válido la ayuda no agrega consulta', () {
      expect(noticeDestination(_notice(_helpKey, help: true)),
          '/help/respond/$_helpId');
      expect(
          noticeDestination(_notice(_helpKey, help: true, patient: 'no-uuid')),
          '/help/respond/$_helpId');
      expect(
          noticeDestination({
            'key': _helpKey,
            'help_response': true,
            'patient_context': {'patient_id': 42}
          }),
          '/help/respond/$_helpId');
    });

    test('una clave de ayuda mal formada no abre la pantalla de ayuda', () {
      expect(
          noticeDestination(_notice('help:../../login', help: true)), isNull);
      expect(
          noticeDestination(_notice('HELP:$_helpId', help: true, view: 'chat')),
          isNull);
      expect(noticeDestination({'key': 5, 'help_response': true}), isNull);
      // Con contexto de paciente cae en la sección por defecto del círculo.
      expect(
          noticeDestination(
              _notice('help:xyz', help: true, patient: _patient, view: 'chat')),
          '/patients/$_patient?section=chat');
    });

    test('las vistas con paciente se traducen a secciones conocidas', () {
      String? go(String? view) =>
          noticeDestination(_notice('k', view: view, patient: _patient));
      expect(go('chat'), '/patients/$_patient?section=chat');
      expect(go('calendar'), '/patients/$_patient?section=health');
      expect(go('routine'), '/patients/$_patient?section=agenda');
      expect(go('dose_alerts'), '/patients/$_patient/dose-alerts');
      expect(go('otra-cosa'), '/patients/$_patient?section=record');
      expect(go(null), '/patients/$_patient?section=record');
    });

    test('un identificador de paciente inválido no genera destino', () {
      expect(noticeDestination(_notice('k', view: 'chat', patient: 'x/../y')),
          isNull);
      expect(
          noticeDestination({
            'view': 'chat',
            'patient_context': {'patient_id': 7}
          }),
          isNull);
      expect(
          noticeDestination({'view': 'chat', 'patient_context': {}}), isNull);
      expect(noticeDestination({'view': 'chat', 'patient_context': 'texto'}),
          isNull);
    });

    test('avisos clínicos de adulto mayor abren Inicio del círculo', () {
      for (final view in ['calendar', 'dose_alerts']) {
        final item = _notice('k', view: view, patient: _patient);
        item['patient_context'] = {'patient_id': _patient, 'role': 'elder'};
        expect(noticeDestination(item), '/patients/$_patient');
      }
    });

    test('sin paciente solo existen destinos globales conocidos', () {
      expect(noticeDestination({'view': 'marketplace'}), '/marketplace');
      expect(noticeDestination({'view': 'account'}), '/invitation');
      expect(noticeDestination({'view': 'support'}),
          consoleScreensEnabled ? '/support' : isNull);
      expect(noticeDestination({'view': 'chat'}), isNull);
      expect(noticeDestination(<String, dynamic>{}), isNull);
    });
  });

  group('ApiNoticesRepository', () {
    late _Adapter adapter;
    late ProviderContainer container;
    late NoticesRepository repo;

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
      repo = container.read(noticesRepositoryProvider);
      addTearDown(() {
        container.dispose();
        api.dispose();
      });
    });

    test('carga la bandeja desde /notifications', () async {
      adapter.body = {
        'items': [_notice('a')],
        'unread': 1
      };
      final data = await repo.load(CancelToken());
      expect(data['unread'], 1);
      expect(adapter.requests.single.method, 'GET');
      expect(adapter.requests.single.path, '/notifications');
    });

    test('marca como leído enviando solo la clave', () async {
      await repo.markRead('help:abc', CancelToken());
      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/notifications/read');
      expect(request.data, {'key': 'help:abc'});
    });

    test('los errores del servidor y la red llegan como ApiException',
        () async {
      adapter
        ..status = 403
        ..body = {
          'error': {'code': 'FORBIDDEN', 'message': 'Aviso no disponible'}
        };
      await expectLater(
          repo.load(CancelToken()),
          throwsA(isA<ApiException>()
              .having((e) => e.message, 'message', 'Aviso no disponible')));
      await expectLater(
          repo.markRead('k', CancelToken()), throwsA(isA<ApiException>()));
      adapter.networkFailure = true;
      await expectLater(
          repo.load(CancelToken()),
          throwsA(isA<ApiException>()
              .having((e) => e.code, 'code', 'NETWORK_ERROR')));
    });
  });

  group('NotificationsScreen', () {
    late _Repo repo;
    late GoRouter router;

    Future<void> mount(WidgetTester t,
        {SessionController Function()? session, bool settle = true}) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(800, 2400);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      router = GoRouter(initialLocation: '/avisos', routes: [
        GoRoute(
            path: '/avisos', builder: (_, __) => const NotificationsScreen()),
        GoRoute(
            path: '/marketplace',
            builder: (_, __) => _page('Destino: mercado')),
        GoRoute(
            path: '/invitation',
            builder: (_, __) => _page('Destino: invitación')),
        GoRoute(
            path: '/patients/:id/dose-alerts',
            builder: (_, s) =>
                _page('Destino: dosis de ${s.pathParameters['id']}')),
        GoRoute(
            path: '/patients/:id',
            builder: (_, s) => _page(
                'Destino: círculo ${s.pathParameters['id']} sección ${s.uri.queryParameters['section']}')),
        GoRoute(
            path: '/help/respond/:key',
            builder: (_, s) => _page(
                'Destino: ayuda ${s.pathParameters['key']} círculo ${s.uri.queryParameters['circle']}')),
      ]);
      addTearDown(router.dispose);
      await t.pumpWidget(ProviderScope(overrides: [
        sessionProvider.overrideWith(session ?? _Session.new),
        noticesRepositoryProvider.overrideWithValue(repo),
      ], child: MaterialApp.router(routerConfig: router)));
      if (settle) await t.pumpAndSettle();
    }

    setUp(() => repo = _Repo());

    Finder notice(String key) => find.byKey(Key('notice-$key'));

    testWidgets('marcar todos usa la operación masiva y recarga la bandeja',
        (t) async {
      repo.items = [_notice('a'), _notice('b')];
      await mount(t);
      final loads = repo.loads;
      await t.tap(find.text('Marcar todas como leídas').hitTestable());
      await t.pumpAndSettle();
      expect(repo.bulkReads, 1);
      expect(repo.reads, isEmpty);
      expect(repo.loads, greaterThan(loads));
    });

    testWidgets('lista avisos con título, círculo y estado de lectura',
        (t) async {
      repo.items = [
        _notice('a', title: 'Nuevo mensaje', name: 'Rosa Ficticia'),
        _notice('b', read: true, name: 'Pedro Ejemplo'),
        42,
        'texto suelto',
      ];
      await mount(t);
      expect(find.text('Avisos'), findsOneWidget);
      expect(find.text('Novedades de tus círculos'), findsOneWidget);
      expect(find.textContaining('no es un servicio de emergencias'),
          findsOneWidget);
      expect(find.text('Avisos de tus círculos'), findsOneWidget);
      expect(find.text('Nuevo mensaje'), findsOneWidget);
      expect(find.text('Novedad en AgeCare'), findsOneWidget);
      expect(find.textContaining('Rosa Ficticia'), findsOneWidget);
      expect(find.textContaining('Pedro Ejemplo'), findsOneWidget);
      expect(find.textContaining('Sin leer'), findsOneWidget);
      expect(find.textContaining('Leído'), findsOneWidget);
      expect(find.byType(ListTile), findsNWidgets(2));
      expect(find.byIcon(Icons.mark_email_unread_outlined), findsOneWidget);
      expect(find.byIcon(Icons.drafts_outlined), findsOneWidget);
      expect(find.text('No tienes avisos disponibles.'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('sin avisos explica que la bandeja está vacía', (t) async {
      await mount(t);
      expect(find.text('No tienes avisos disponibles.'), findsOneWidget);
      expect(find.byType(ListTile), findsNothing);
    });

    testWidgets('mientras carga muestra progreso y luego el contenido',
        (t) async {
      repo.loadGate = Completer<void>();
      repo.items = [_notice('a', title: 'Aviso cargado')];
      await mount(t, settle: false);
      await t.pump();
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Aviso cargado'), findsNothing);
      repo.loadGate!.complete();
      await t.pumpAndSettle();
      expect(find.text('Aviso cargado'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('sin sesión no consulta al servidor y muestra bandeja vacía',
        (t) async {
      await mount(t, session: _NoSession.new);
      expect(repo.loads, 0);
      expect(find.text('No tienes avisos disponibles.'), findsOneWidget);
    });

    testWidgets('si falla la carga ofrece reintentar y se recupera', (t) async {
      repo.loadError = ApiException.network();
      await mount(t);
      expect(find.text('No pudimos actualizar tus avisos.'), findsOneWidget);
      expect(find.text('Avisos en el teléfono'), findsOneWidget);
      expect(find.text('No tienes avisos disponibles.'), findsNothing);
      repo.loadError = null;
      repo.items = [_notice('a', title: 'Recuperado')];
      await t.tap(find.text('Reintentar'));
      await t.pumpAndSettle();
      expect(find.text('Recuperado'), findsOneWidget);
      expect(find.text('No pudimos actualizar tus avisos.'), findsNothing);
    });

    testWidgets('el botón de actualizar y volver a primer plano recargan',
        (t) async {
      repo.items = [_notice('a', title: 'Primero')];
      await mount(t);
      expect(repo.loads, 1);
      repo.items = [_notice('a', title: 'Segundo')];
      await t.tap(find.byTooltip('Actualizar avisos'));
      await t.pumpAndSettle();
      expect(repo.loads, 2);
      expect(find.text('Segundo'), findsOneWidget);
      repo.items = [_notice('a', title: 'Tercero')];
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(repo.loads, 3);
      expect(find.text('Tercero'), findsOneWidget);
    });

    testWidgets('abrir un aviso lo marca leído, recarga y navega al círculo',
        (t) async {
      repo.items = [
        _notice('chat-1',
            title: 'Mensaje nuevo',
            view: 'chat',
            patient: _patient,
            name: 'Rosa Ficticia')
      ];
      await mount(t);
      repo.items = [
        _notice('chat-1',
            title: 'Mensaje nuevo',
            read: true,
            view: 'chat',
            patient: _patient,
            name: 'Rosa Ficticia')
      ];
      await t.tap(notice('chat-1'));
      await t.pumpAndSettle();
      expect(repo.reads, ['chat-1']);
      expect(repo.loads, 2);
      expect(
          find.text('Destino: círculo $_patient sección chat'), findsOneWidget);
      router.pop();
      await t.pumpAndSettle();
      expect(find.textContaining('Leído'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(t.widget<ListTile>(notice('chat-1')).onTap, isNotNull);
    });

    testWidgets('una respuesta de ayuda abre la pantalla de ayuda del círculo',
        (t) async {
      repo.items = [
        _notice(_helpKey, help: true, patient: _patient, title: 'Piden ayuda')
      ];
      await mount(t);
      await t.tap(notice(_helpKey));
      await t.pumpAndSettle();
      expect(repo.reads, [_helpKey]);
      expect(find.text('Destino: ayuda $_helpId círculo $_patient'),
          findsOneWidget);
    });

    testWidgets('las alertas de dosis y los avisos globales tienen su destino',
        (t) async {
      repo.items = [
        _notice('dosis', view: 'dose_alerts', patient: _patient),
        _notice('mercado', view: 'marketplace'),
        _notice('cuenta', view: 'account'),
      ];
      await mount(t);
      await t.tap(notice('dosis'));
      await t.pumpAndSettle();
      expect(find.text('Destino: dosis de $_patient'), findsOneWidget);
      router.pop();
      await t.pumpAndSettle();
      await t.tap(notice('mercado'));
      await t.pumpAndSettle();
      expect(find.text('Destino: mercado'), findsOneWidget);
      router.pop();
      await t.pumpAndSettle();
      await t.tap(notice('cuenta'));
      await t.pumpAndSettle();
      expect(find.text('Destino: invitación'), findsOneWidget);
      expect(repo.reads, ['dosis', 'mercado', 'cuenta']);
    });

    testWidgets('un aviso sin destino conocido solo se marca como leído',
        (t) async {
      repo.items = [_notice('suelto', title: 'Sin destino', view: 'raro')];
      await mount(t);
      await t.tap(notice('suelto'));
      await t.pumpAndSettle();
      expect(repo.reads, ['suelto']);
      expect(find.textContaining('Destino:'), findsNothing);
      expect(find.text('Sin destino'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('si marcar como leído falla muestra el mensaje y no navega',
        (t) async {
      repo.items = [_notice('a', view: 'marketplace')];
      repo.onRead = (_) async => throw const ApiException(
          statusCode: 403,
          code: 'FORBIDDEN',
          message: 'Ya no tienes acceso a este aviso');
      await mount(t);
      await t.tap(notice('a'));
      await t.pumpAndSettle();
      expect(find.text('Ya no tienes acceso a este aviso'), findsOneWidget);
      expect(find.textContaining('Destino:'), findsNothing);
      expect(repo.loads, 2);
      expect(t.widget<ListTile>(notice('a')).onTap, isNotNull);
    });

    testWidgets('un fallo desconocido pide actualizar e intentar de nuevo',
        (t) async {
      repo.items = [_notice('a', view: 'marketplace')];
      repo.onRead = (_) async => throw StateError('respuesta perdida');
      await mount(t);
      await t.tap(notice('a'));
      await t.pumpAndSettle();
      expect(
          find.text(
              'No pudimos comprobar este aviso. Actualiza e inténtalo de nuevo.'),
          findsOneWidget);
      // Un nuevo intento correcto limpia el mensaje.
      repo.onRead = null;
      await t.tap(notice('a'));
      await t.pumpAndSettle();
      expect(find.text('Destino: mercado'), findsOneWidget);
      expect(
          find.text(
              'No pudimos comprobar este aviso. Actualiza e inténtalo de nuevo.'),
          findsNothing);
    });

    testWidgets('mientras un aviso se procesa los demás quedan bloqueados',
        (t) async {
      final gate = Completer<void>();
      repo.items = [_notice('a', title: 'Uno'), _notice('b', title: 'Dos')];
      repo.onRead = (_) => gate.future;
      await mount(t);
      await t.tap(notice('a'));
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(t.widget<ListTile>(notice('a')).onTap, isNull);
      expect(t.widget<ListTile>(notice('b')).onTap, isNull);
      await t.tap(notice('b'), warnIfMissed: false);
      await t.pump();
      expect(repo.reads, ['a']);
      gate.complete();
      await t.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(t.widget<ListTile>(notice('b')).onTap, isNotNull);
    });

    testWidgets(
        'si la cuenta cambia durante la marca no se navega ni se recarga',
        (t) async {
      final gate = Completer<void>();
      repo.items = [_notice('a', view: 'marketplace')];
      repo.onRead = (_) => gate.future;
      await mount(t);
      final container = ProviderScope.containerOf(
          t.element(find.byType(NotificationsScreen)));
      await t.tap(notice('a'));
      await t.pump();
      await container.read(sessionProvider.notifier).logout();
      await t.pumpAndSettle();
      final loadsBefore = repo.loads;
      gate.complete();
      await t.pumpAndSettle();
      expect(find.textContaining('Destino:'), findsNothing);
      expect(repo.loads, loadsBefore);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('No tienes avisos disponibles.'), findsOneWidget);
    });
  });
}
