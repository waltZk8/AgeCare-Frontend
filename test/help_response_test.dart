import 'package:agecare_app/features/notifications/call_actions.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/providers/core_providers.dart';
import 'package:agecare_app/core/storage/token_storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:agecare_app/core/reminders/incoming_help.dart';
import 'package:agecare_app/features/notifications/help_response_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _HelpHttp implements HttpClientAdapter {
  _HelpHttp(this.state);
  final String state;
  final requests = <String>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options.method);
    return ResponseBody.fromString(
        jsonEncode({
          'state': state,
          'attended_by': state == 'attended' ? 'Persona QA' : null,
          'devices_accepted': 1,
          'by_me': false,
          'patient_id': '00000000-0000-4000-8000-000000000001',
          'can_respond': state == 'pending',
        }),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json']
        });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;
  testWidgets('sin red conserva el camino al círculo conocido y no responde',
      (tester) async {
    var responses = 0;
    final router = GoRouter(routes: [
      GoRoute(
          path: '/',
          builder: (_, __) => const HelpResponseScreen(
              alert: 'qa', patient: '00000000-0000-4000-8000-000000000001')),
      GoRoute(
          path: '/patients/:id',
          builder: (_, __) =>
              const Scaffold(body: Text('Mensajes del círculo QA'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(overrides: [
      caregiverContactsProvider.overrideWithValue((_, __) async => []),
      readHelpProvider
          .overrideWithValue((_) async => throw StateError('Sin red')),
      attendHelpProvider.overrideWithValue((_) async {
        responses++;
        return const HelpState('attended', null, 1, true);
      }),
    ], child: MaterialApp.router(routerConfig: router)));
    await tester.pumpAndSettle();
    expect(find.text('Voy a atender'), findsNothing);
    await tester.tap(find.text('Abrir mensajes del círculo').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Mensajes del círculo QA'), findsOneWidget);
    expect(responses, 0);
  });
  for (final state in ['attended', 'cancelled', 'expired']) {
    testWidgets(
        'consulta $state antes de responder y conserva acceso a mensajes',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final storage = TokenStorage();
      await storage.saveTokens(
          accessToken: 'fixture', refreshToken: 'fixture-refresh');
      final adapter = _HelpHttp(state);
      final http = Dio(BaseOptions(baseUrl: 'https://qa.invalid/api/v1'))
        ..httpClientAdapter = adapter;
      final api = ApiClient(tokenStorage: storage, dioClient: http);
      addTearDown(api.dispose);
      final router = GoRouter(routes: [
        GoRoute(
            path: '/',
            builder: (_, __) => const HelpResponseScreen(alert: 'qa')),
        GoRoute(
            path: '/patients/:id',
            builder: (_, route) => Scaffold(
                body: Text(
                    'Mensajes QA ${route.uri.queryParameters['section']}'))),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          caregiverContactsProvider.overrideWithValue((_, __) async => []),
          apiClientProvider.overrideWithValue(api)
        ],
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pumpAndSettle();
      expect(adapter.requests, ['GET']);
      expect(find.text('Voy a atender'), findsNothing);
      final circle = find.text('Abrir mensajes del círculo');
      expect(circle, findsOneWidget);
      await tester.tap(circle.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Mensajes QA chat'), findsOneWidget);
    });
  }
  testWidgets('responder sin red permite reintentar y solo confirma al guardar',
      (tester) async {
    var attempts = 0;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        caregiverContactsProvider.overrideWithValue((_, __) async => []),
        readHelpProvider.overrideWithValue(
            (_) async => const HelpState('pending', null, 1, false)),
        attendHelpProvider.overrideWithValue((_) async {
          attempts++;
          if (attempts == 1) throw StateError('Sin conexión');
          return const HelpState('attended', 'Persona QA', 1, true);
        }),
      ],
      child: const MaterialApp(home: HelpResponseScreen(alert: 'qa')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Tu respuesta quedó registrada.'), findsNothing);
    await tester.tap(find.text('Voy a atender'), warnIfMissed: true);
    await tester.pumpAndSettle();
    expect(find.text('No pudimos confirmar tu respuesta. Reintenta.'),
        findsOneWidget);
    expect(find.text('Tu respuesta quedó registrada.'), findsNothing);
    await tester.tap(find.text('Voy a atender'), warnIfMissed: true);
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('Tu respuesta quedó registrada.'), findsOneWidget);
    expect(find.text('Voy a atender'), findsNothing);
  });

  testWidgets('una respuesta anterior identifica a quien ya va a atender',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        caregiverContactsProvider.overrideWithValue((_, __) async => []),
        readHelpProvider.overrideWithValue(
            (_) async => const HelpState('pending', null, 1, false)),
        attendHelpProvider.overrideWithValue(
            (_) async => const HelpState('attended', 'Persona QA', 2, false)),
      ],
      child: const MaterialApp(home: HelpResponseScreen(alert: 'qa')),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Voy a atender'), warnIfMissed: true);
    await tester.pumpAndSettle();
    expect(find.text('Persona QA va a atender.'), findsOneWidget);
    expect(find.text('Tu respuesta quedó registrada.'), findsNothing);
  });
}
