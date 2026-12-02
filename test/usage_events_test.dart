import 'dart:async';

import 'package:agecare_app/core/diagnostics/usage_events.dart';
import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/providers/core_providers.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Session extends SessionController {
  void switchAccount(String? id) {
    state = AsyncData(id == null
        ? null
        : SessionUser(
            id: id,
            fullName: 'Prueba',
            email: 'test@example.invalid',
            profile: RoleType.family,
            emailVerified: true));
  }

  @override
  Future<SessionUser?> build() async => const SessionUser(
      id: 'family',
      fullName: 'Prueba',
      email: 'family@example.invalid',
      profile: RoleType.family,
      emailVerified: true);
}

void main() {
  testWidgets('wire batches follow the active account after leaving a screen',
      (t) async {
    final sent = <RequestOptions>[];
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        sent.add(options);
        handler.resolve(Response(requestOptions: options, statusCode: 204));
      }));
    final client = ApiClient(dioClient: dio);
    final session = _Session();
    final container = ProviderContainer(overrides: [
      apiClientProvider.overrideWithValue(client),
      sessionProvider.overrideWith(() => session),
      usageEnabledProvider.overrideWithValue(true),
    ]);
    addTearDown(client.dispose);
    addTearDown(container.dispose);
    await container.read(sessionProvider.future);
    Future<void> open(UsageFeature feature) =>
        t.pumpWidget(UncontrolledProviderScope(
            container: container,
            child: UsageScreen(feature: feature, child: const SizedBox())));
    await open(UsageFeature.photos);
    await t.pumpWidget(const SizedBox());
    session.switchAccount(null);
    session.switchAccount('second');
    await open(UsageFeature.marketplace);
    await t.pumpWidget(const SizedBox());
    await t.pump(UsageQueue.interval);
    expect(sent.single.path, '/usage/events');
    final rows = sent.single.data['events'] as List;
    expect(rows.single, containsPair('feature', 'marketplace'));
    expect(rows.single.keys.toSet(),
        {'event_id', 'feature', 'action', 'platform', 'app_version'});
  });

  testWidgets('one opening per mount, timed flush and stable IDs on retry',
      (tester) async {
    final sent = <List<Map<String, String>>>[];
    final queue = UsageQueue((events, cancel) async {
      sent.add(events);
      if (sent.length == 1) {
        throw DioException(requestOptions: RequestOptions());
      }
    });
    addTearDown(queue.clear);
    final container = ProviderContainer(overrides: [
      usageEnabledProvider.overrideWithValue(true),
      usageQueueProvider.overrideWithValue(queue),
      sessionProvider.overrideWith(_Session.new),
    ]);
    addTearDown(container.dispose);
    await container.read(sessionProvider.future);
    Widget screen(String text) => UncontrolledProviderScope(
        container: container,
        child: Directionality(
            textDirection: TextDirection.ltr,
            child: UsageScreen(
                feature: UsageFeature.homeTrafficLight, child: Text(text))));
    await tester.pumpWidget(screen('Inicio'));
    await tester.pumpWidget(screen('Inicio actualizado'));
    expect(sent, isEmpty);
    await tester.pump(UsageQueue.interval);
    expect(sent.single.single['feature'], 'home_traffic_light');
    expect(sent.single.single['action'], 'opened');
    expect(find.text('Inicio actualizado'), findsOneWidget);
    await tester.pump(UsageQueue.interval);
    expect(sent.last, sent.first);
    expect(sent, hasLength(2));
  });

  testWidgets(
      '50 opens flush together and a session change discards pending work',
      (tester) async {
    final gate = Completer<void>();
    final calls = <List<Map<String, String>>>[];
    final tokens = <CancelToken>[];
    final queue = UsageQueue((events, cancel) async {
      calls.add(events);
      tokens.add(cancel);
      await gate.future;
    });
    for (var i = 0; i < 51; i++) {
      queue.opened(UsageFeature.photos);
    }
    expect(calls.single, hasLength(50));
    expect(calls.single.map((e) => e['event_id']).toSet(), hasLength(50));
    queue.clear();
    expect(tokens.single.isCancelled, isTrue);
    gate.complete();
    await tester.pump(UsageQueue.interval);
    expect(calls, hasLength(1));
    queue.opened(UsageFeature.checkin);
    await tester.pump(UsageQueue.interval);
    expect(calls.last.single['feature'], 'checkin');
    queue.clear();
  });
}
