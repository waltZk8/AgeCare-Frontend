import 'dart:async';

import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/providers/core_providers.dart';
import 'package:agecare_app/core/router/app_router.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/settings/terms_gate.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _PairedElder extends SessionController {
  _PairedElder({this.paired = true});
  final bool paired;

  @override
  Future<SessionUser?> build() async => SessionUser(
        id: 'elder-qa',
        fullName: 'Cuenta QA',
        email: paired ? 'qa@assisted.agecare.invalid' : 'qa@example.invalid',
        emailVerified: false,
        profile: RoleType.elder,
      );
}

void main() {
  testWidgets('bloquea enlaces y atrás con pendiente guardado incluso sin red',
      (t) async {
    final dio = Dio();
    dio.interceptors.add(InterceptorsWrapper(
        onRequest: (r, handler) => handler.reject(DioException.connectionError(
            requestOptions: r, reason: 'offline QA'))));
    final box = ProviderContainer(overrides: [
      sessionProvider.overrideWith(_PairedElder.new),
      apiClientProvider.overrideWithValue(ApiClient(dioClient: dio)),
      termsReadPending.overrideWithValue((id) async => id == 'elder-qa'),
    ]);
    addTearDown(box.dispose);
    final router = box.read(routerProvider);
    await t.pumpWidget(UncontrolledProviderScope(
        container: box, child: MaterialApp.router(routerConfig: router)));
    await t.pumpAndSettle();
    router.go('/notifications');
    await t.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/accept-terms');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Cerrar sesión'), findsOneWidget);
    expect(find.text('Llamar a emergencias'), findsOneWidget);
    expect(find.text('Novedades de tus círculos'), findsNothing);
  });

  for (final saved in [false, true, null]) {
    testWidgets('revalidación en segundo plano con decisión local $saved',
        (t) async {
      final dio = Dio();
      final response = Completer<void>();
      final writes = <(String, bool)>[];
      var requested = false;
      dio.interceptors.add(InterceptorsWrapper(onRequest: (r, handler) async {
        expect(r.path, '/terms/current');
        requested = true;
        await response.future;
        handler.resolve(Response(requestOptions: r, data: {
          'configured': true,
          'version': 'nueva-qa',
          'requires_acceptance': true
        }));
      }));
      final box = ProviderContainer(overrides: [
        sessionProvider.overrideWith(() => _PairedElder(paired: false)),
        apiClientProvider.overrideWithValue(ApiClient(dioClient: dio)),
        termsReadPending.overrideWithValue((user) async {
          expect(user, 'elder-qa');
          return saved;
        }),
        termsWritePending.overrideWithValue((user, pending) async {
          writes.add((user, pending));
        }),
      ]);
      addTearDown(box.dispose);
      final router = box.read(routerProvider);
      await t.pumpWidget(UncontrolledProviderScope(
          container: box, child: MaterialApp.router(routerConfig: router)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      final path = saved == false ? '/account' : '/accept-terms';
      expect(requested, isTrue);
      expect(router.routeInformationProvider.value.uri.path, path);
      expect(writes, isEmpty);
      response.complete();
      await t.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/accept-terms');
      expect(find.text('Versión nueva-qa'), findsOneWidget);
      expect(writes, [('elder-qa', true)]);
    });
  }

  test('servidor antiguo libera una cuenta sin pendiente previo', () async {
    final dio = Dio();
    dio.interceptors.add(InterceptorsWrapper(
        onRequest: (r, handler) => handler.reject(DioException.badResponse(
              statusCode: 404,
              requestOptions: r,
              response: Response(requestOptions: r, statusCode: 404),
            ))));
    final box = ProviderContainer(overrides: [
      sessionProvider.overrideWith(_PairedElder.new),
      apiClientProvider.overrideWithValue(ApiClient(dioClient: dio)),
      termsReadPending.overrideWithValue((_) async => null),
    ]);
    addTearDown(box.dispose);
    await box.read(sessionProvider.future);
    final sub = box.listen(termsDecisionProvider('elder-qa'), (_, __) {});
    addTearDown(sub.close);
    final decision = await box.read(termsDecisionProvider('elder-qa').future);
    expect(decision.pending, isFalse);
  });
}
