import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/providers/core_providers.dart';
import 'package:agecare_app/core/storage/token_storage.dart';
import 'package:agecare_app/features/notifications/help_receiver_settings.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// Servidor ficticio de permisos de ayuda: conserva el estado de cada médico
/// y registra las llamadas para comprobar lo que la pantalla envía.
class _Server implements HttpClientAdapter {
  final doctors = <Map<String, dynamic>>[
    {'id': 'm1', 'name': 'Dra. Ficticia', 'enabled': true},
    {'id': 'm2', 'name': 'Dr. Ejemplo', 'enabled': false},
  ];
  final calls = <String>[];
  final bodies = <Object?>[];
  int listStatus = 200;
  int putStatus = 200;
  Completer<void>? putGate;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    calls.add('${options.method} ${options.path}');
    ResponseBody json(Object body, int status) =>
        ResponseBody.fromString(jsonEncode(body), status, headers: {
          Headers.contentTypeHeader: ['application/json']
        });
    if (options.method == 'PUT') {
      bodies.add(options.data);
      await putGate?.future;
      if (putStatus == 200) {
        final id = options.path.split('/').last;
        final enabled = (options.data as Map)['enabled'] as bool;
        doctors.firstWhere((d) => d['id'] == id)['enabled'] = enabled;
        return json({}, 200);
      }
      return json({
        'error': {'code': 'X', 'message': 'no'}
      }, putStatus);
    }
    if (listStatus != 200) {
      return json({
        'error': {'code': 'X', 'message': 'no'}
      }, listStatus);
    }
    return json({'items': doctors}, 200);
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _open(WidgetTester tester, _Server server) async {
  FlutterSecureStorage.setMockInitialValues({});
  final storage = TokenStorage();
  await storage.saveTokens(accessToken: 'fixture', refreshToken: 'fixture-r');
  final http = Dio(BaseOptions(baseUrl: 'https://qa.invalid/api/v1'))
    ..httpClientAdapter = server;
  final api = ApiClient(tokenStorage: storage, dioClient: http);
  addTearDown(api.dispose);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 1200);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(ProviderScope(
    overrides: [apiClientProvider.overrideWithValue(api)],
    child: MaterialApp(
      home: Builder(
          builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) =>
                            const HelpReceiverSettings(patient: 'pac1')),
                    child: const Text('Abrir permisos'),
                  ),
                ),
              )),
    ),
  ));
  await tester.tap(find.text('Abrir permisos'));
  await tester.pumpAndSettle();
}

bool _on(WidgetTester tester, String name) => tester
    .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, name))
    .value;

void main() {
  testWidgets('lista los médicos con su interruptor según el permiso',
      (tester) async {
    final server = _Server();
    await _open(tester, server);
    expect(find.text('Pedidos de ayuda al médico'), findsOneWidget);
    expect(server.calls, ['GET /patients/pac1/help-alerts/receivers']);
    expect(_on(tester, 'Dra. Ficticia'), isTrue);
    expect(_on(tester, 'Dr. Ejemplo'), isFalse);
  });

  testWidgets('sin médicos explica que el círculo no tiene ninguno',
      (tester) async {
    final server = _Server()..doctors.clear();
    await _open(tester, server);
    expect(find.text('Este círculo no tiene médicos.'), findsOneWidget);
    expect(find.byType(SwitchListTile), findsNothing);
  });

  testWidgets('al activar un médico envía su permiso y recarga la lista',
      (tester) async {
    final server = _Server();
    await _open(tester, server);
    await tester.tap(find.widgetWithText(SwitchListTile, 'Dr. Ejemplo'));
    await tester.pumpAndSettle();
    expect(
        server.calls, contains('PUT /patients/pac1/help-alerts/receivers/m2'));
    expect(server.bodies.single, {'enabled': true});
    expect(_on(tester, 'Dr. Ejemplo'), isTrue);
    // Tras guardar se vuelve a consultar el estado real.
    expect(server.calls.where((c) => c.startsWith('GET')).length, 2);
    expect(find.textContaining('No pudimos confirmar'), findsNothing);
  });

  testWidgets('al desactivar un médico envía enabled en falso', (tester) async {
    final server = _Server();
    await _open(tester, server);
    await tester.tap(find.widgetWithText(SwitchListTile, 'Dra. Ficticia'));
    await tester.pumpAndSettle();
    expect(server.bodies.single, {'enabled': false});
    expect(_on(tester, 'Dra. Ficticia'), isFalse);
  });

  testWidgets('mientras guarda bloquea los interruptores', (tester) async {
    final server = _Server()..putGate = Completer<void>();
    await _open(tester, server);
    await tester.tap(find.widgetWithText(SwitchListTile, 'Dr. Ejemplo'));
    await tester.pump();
    for (final name in ['Dra. Ficticia', 'Dr. Ejemplo']) {
      expect(
          tester
              .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, name))
              .onChanged,
          isNull);
    }
    server.putGate!.complete();
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<SwitchListTile>(
                find.widgetWithText(SwitchListTile, 'Dr. Ejemplo'))
            .onChanged,
        isNotNull);
  });

  testWidgets('si el guardado falla avisa y deja el permiso como estaba',
      (tester) async {
    final server = _Server()..putStatus = 500;
    await _open(tester, server);
    await tester.tap(find.widgetWithText(SwitchListTile, 'Dr. Ejemplo'));
    await tester.pumpAndSettle();
    expect(find.text('No pudimos confirmar el cambio. Reintenta.'),
        findsOneWidget);
    expect(_on(tester, 'Dr. Ejemplo'), isFalse);
    expect(
        tester
            .widget<SwitchListTile>(
                find.widgetWithText(SwitchListTile, 'Dr. Ejemplo'))
            .onChanged,
        isNotNull);
    // Un reintento exitoso limpia el aviso.
    server.putStatus = 200;
    await tester.tap(find.widgetWithText(SwitchListTile, 'Dr. Ejemplo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No pudimos confirmar'), findsNothing);
    expect(_on(tester, 'Dr. Ejemplo'), isTrue);
  });

  testWidgets('si la consulta falla ofrece reintentar y luego muestra la lista',
      (tester) async {
    final server = _Server()..listStatus = 500;
    await _open(tester, server);
    expect(find.text('No pudimos consultar los permisos de ayuda.'),
        findsOneWidget);
    expect(find.byType(SwitchListTile), findsNothing);
    server.listStatus = 200;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(
        find.text('No pudimos consultar los permisos de ayuda.'), findsNothing);
    expect(_on(tester, 'Dra. Ficticia'), isTrue);
  });

  testWidgets('Cerrar descarta el diálogo', (tester) async {
    await _open(tester, _Server());
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.text('Pedidos de ayuda al médico'), findsNothing);
    expect(find.text('Abrir permisos'), findsOneWidget);
  });
}
