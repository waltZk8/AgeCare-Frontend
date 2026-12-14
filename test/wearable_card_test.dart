import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/features/wearable/spike_connector.dart';
import 'package:agecare_app/features/wearable/wearable_card.dart';
import 'package:agecare_app/features/wearable/wearable_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spike_flutter_sdk/spike_flutter_sdk.dart' as spike;

class FakeRepo implements WearableRepository {
  WearableStatus value = const WearableStatus(LinkState.notLinked, false);
  ApiException? statusError, grantError;
  final calls = <String>[];
  int statusChecks = 0;
  WearableSyncResult? syncResult;
  ApiException? syncError;
  @override
  Future<WearableStatus> status() async {
    statusChecks++;
    if (statusError != null) throw statusError!;
    return value;
  }

  @override
  Future<String> grant() async {
    if (grantError != null) throw grantError!;
    calls.add('grant');
    value = const WearableStatus(LinkState.notLinked, true);
    return 'test-v2';
  }

  @override
  Future<void> link() async {
    calls.add('link');
    value = value.withState(LinkState.pending);
  }

  @override
  Future<String> grantExtended(String version) async {
    calls.add('extended-consent:$version');
    value = WearableStatus(value.state, true,
        extendedPolicyVersion: version, extendedConsent: true);
    return version;
  }

  @override
  Future<SpikeCredentials> connection() async {
    calls.add('connection');
    return SpikeCredentials(42, 'opaque', 'fixture',
        includesSleepOxygen: value.extendedConsent);
  }

  @override
  Future<WearableSyncResult> sync() async {
    calls.add('sync');
    if (syncError != null) throw syncError!;
    final result = syncResult ?? (status: value.state, inserted: 0);
    value = value.withState(result.status);
    return result;
  }

  @override
  Future<void> revoke() async {
    calls.add('revoke');
    value = const WearableStatus(LinkState.revoked, false);
  }
}

class FakeConnector implements SpikeConnector {
  @override
  bool get available => true;
  SpikeCredentials? received;
  WearableConnectionError? error;
  @override
  Future<void> connect(SpikeCredentials credentials) async {
    received = credentials;
    if (error != null) throw error!;
  }
}

void main() {
  test('el backfill de sueño incluye la noche anterior', () {
    expect(RealSpikeConnector.backfillDays, greaterThanOrEqualTo(2));
  });

  test(
      'el conector mantiene los tipos base y declara sueño y oxígeno ampliados',
      () {
    expect(RealSpikeConnector.metrics,
        [spike.MetricType.stepsTotal, spike.MetricType.heartrate]);
    expect(RealSpikeConnector.extendedMetrics, contains(spike.MetricType.spo2));
    expect(RealSpikeConnector.sleepConfigs.single.includeMetricTypes, {
      spike.MetricType.sleepDuration,
      spike.MetricType.sleepDurationDeep,
      spike.MetricType.sleepDurationLight,
      spike.MetricType.sleepDurationRem,
      spike.MetricType.sleepDurationAwake,
    });
  });
  test(
      'repositorio solicita la firma del usuario por POST y valida el contrato',
      () async {
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    final signature = 'ab' * 32;
    final payload = <String, dynamic>{
      'application_id': 42,
      'end_user_id': 'opaque',
      'signature': signature
    };
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      expect(options.method, 'POST');
      expect(options.path, '/patients/patient/wearable/spike-connection');
      handler.resolve(
          Response(requestOptions: options, data: payload, statusCode: 200));
    }));
    final repo = ApiWearableRepository(dio, 'patient', CancelToken());
    final credentials = await repo.connection();
    expect(credentials.signature, signature);
    expect(credentials.applicationId, 42);
    expect(credentials.endUserId, 'opaque');
    expect(credentials.includesSleepOxygen, isFalse);
    payload['includes_sleep_oxygen'] = true;
    expect((await repo.connection()).includesSleepOxygen, isTrue);
    payload['signature'] = '';
    await expectLater(repo.connection(), throwsFormatException);
  });
  test('repositorio sincroniza por POST y valida el resultado', () async {
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    final payload = <String, dynamic>{'status': 'active', 'inserted': 2};
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      expect(options.method, 'POST');
      expect(options.path, '/patients/patient/wearable/sync');
      handler.resolve(Response(requestOptions: options, data: payload));
    }));
    final repo = ApiWearableRepository(dio, 'patient', CancelToken());
    expect(await repo.sync(), (status: LinkState.active, inserted: 2));
    payload['inserted'] = -1;
    await expectLater(repo.sync(), throwsFormatException);
  });

  late FakeRepo repo;
  late FakeConnector connector;
  setUp(() {
    repo = FakeRepo();
    connector = FakeConnector();
  });
  Future<void> show(WidgetTester t,
      {bool noop = false, double scale = 1}) async {
    await t.pumpWidget(ProviderScope(
        overrides: [
          wearableRepositoryProvider.overrideWith((ref, id) => repo),
          spikeConnectorProvider
              .overrideWithValue(noop ? const NoopSpikeConnector() : connector),
        ],
        child: MaterialApp(
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!),
            home: const Scaffold(
                body: SingleChildScrollView(
                    child: WearableCard(
                        key: ValueKey('patient'), patientId: 'patient'))))));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text));
    await t.tap(find.text(text), warnIfMissed: true);
    await t.pumpAndSettle();
  }

  testWidgets('consentimiento, sesión y confirmación del servidor', (t) async {
    await show(t);
    await tap(t, 'Autorizar el uso de estos datos');
    expect(find.text('Política aceptada: test-v2'), findsOneWidget);
    await tap(t, 'Vincular reloj');
    expect(repo.calls, ['grant', 'link', 'connection', 'sync']);
    expect(connector.received?.endUserId, 'opaque');
    expect(connector.received?.applicationId, 42);
    expect(connector.received?.signature, 'fixture');
    expect(find.text('Pendiente de confirmación'), findsOneWidget);
    expect(
        find
            .text('Todavía no hay lecturas nuevas. Prueba en unos minutos.')
            .hitTestable(),
        findsOneWidget);
    repo.syncResult = (status: LinkState.active, inserted: 2);
    await tap(t, 'Sincronizar lecturas');
    expect(repo.calls, ['grant', 'link', 'connection', 'sync', 'sync']);
    expect(find.text('Reloj conectado'), findsOneWidget);
    expect(find.text('Se guardaron 2 lecturas nuevas.').hitTestable(),
        findsOneWidget);
    await tap(t, 'Sincronizar lecturas');
    expect(repo.calls,
        ['grant', 'link', 'connection', 'sync', 'sync', 'connection', 'sync']);
  });

  testWidgets(
      'la autorización adicional es explícita y no reinicia la vinculación',
      (t) async {
    repo.value = const WearableStatus(LinkState.active, true,
        extendedPolicyVersion: 'sleep-v2');
    await show(t);
    await tap(t, 'Sincronizar lecturas');
    expect(connector.received?.includesSleepOxygen, isFalse);
    await tap(t, 'Autorizar sueño y oxígeno');
    expect(repo.calls, ['connection', 'sync', 'extended-consent:sleep-v2']);
    await tap(t, 'Sincronizar lecturas');
    expect(connector.received?.includesSleepOxygen, isTrue);
    expect(repo.calls, [
      'connection',
      'sync',
      'extended-consent:sleep-v2',
      'connection',
      'sync'
    ]);
  });
  testWidgets('permiso denegado permite recuperar el estado pendiente',
      (t) async {
    repo.value = const WearableStatus(LinkState.pending, true);
    connector.error = RealSpikeConnector.denied;
    await show(t);
    await tap(t, 'Retomar vinculación');
    expect(find.text(RealSpikeConnector.denied.message), findsOneWidget);
    expect(repo.calls, ['link', 'connection']);
    expect(find.text('Reloj conectado'), findsNothing);
    await tap(t, 'Actualizar estado del reloj');
    expect(find.text('Retomar vinculación'), findsOneWidget);
  });
  testWidgets(
      'al sincronizar una vinculación pendiente con autorización ampliada pide permisos',
      (t) async {
    repo.value = const WearableStatus(LinkState.pending, true,
        extendedPolicyVersion: 'sleep-v2');
    await show(t);
    await tap(t, 'Autorizar sueño y oxígeno');
    await tap(t, 'Sincronizar lecturas');
    expect(connector.received?.includesSleepOxygen, isTrue);
    expect(
        repo.calls,
        containsAllInOrder(
            ['extended-consent:sleep-v2', 'connection', 'sync']));
  });
  testWidgets('un fallo de Spike queda visible y permite consultar de nuevo',
      (t) async {
    repo.value = const WearableStatus(LinkState.pending, true);
    repo.syncError = const ApiException(
      statusCode: 502,
      code: 'PROVIDER_RESPONSE_INVALID',
      message: '',
    );
    await show(t);
    await tap(t, 'Sincronizar lecturas');
    expect(
      find
          .text('No pudimos sincronizar las lecturas. Prueba en unos minutos.')
          .hitTestable(),
      findsOneWidget,
    );
    repo.syncError = null;
    repo.syncResult = (status: LinkState.active, inserted: 1);
    await tap(t, 'Sincronizar lecturas');
    expect(
        find.text('Se guardó 1 lectura nueva.').hitTestable(), findsOneWidget);
    expect(repo.calls, ['sync', 'sync']);
  });
  for (final size in [const Size(320, 640), const Size(768, 1024)]) {
    testWidgets('consentimiento con texto al 200 % en $size', (t) async {
      await t.binding.setSurfaceSize(size);
      addTearDown(() => t.binding.setSurfaceSize(null));
      await show(t, scale: 2);
      for (final button in find.byType(OutlinedButton).evaluate()) {
        expect(t.getSize(find.byWidget(button.widget)).height,
            greaterThanOrEqualTo(64));
      }
      await tap(t, 'Autorizar el uso de estos datos');
      expect(find.text('Política aceptada: test-v2'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('política sin configurar', (t) async {
    repo.grantError = const ApiException(
        statusCode: 409, code: 'CONSENT_POLICY_NOT_CONFIGURED', message: '');
    await show(t, noop: true);
    await tap(t, 'Autorizar el uso de estos datos');
    expect(find.text('Función aún no habilitada'), findsOneWidget);
    expect(repo.calls, isEmpty);
  });
  testWidgets('sesión vencida al sincronizar indica volver a ingresar',
      (t) async {
    repo.value = const WearableStatus(LinkState.active, true);
    repo.syncError =
        const ApiException(statusCode: 401, code: 'UNAUTHORIZED', message: '');
    await show(t);
    await tap(t, 'Sincronizar lecturas');
    expect(
        find.text('Tu sesión venció. Vuelve a iniciar sesión.').hitTestable(),
        findsOneWidget);
    expect(find.text('Sincronizar lecturas'), findsNothing);
  });

  testWidgets('acceso denegado', (t) async {
    repo.statusError =
        const ApiException(statusCode: 403, code: 'FORBIDDEN', message: '');
    await show(t);
    expect(find.textContaining('no tiene permiso'), findsOneWidget);
    expect(find.text('Vincular reloj'), findsNothing);
  });
  testWidgets('revocar aunque el conector móvil esté apagado', (t) async {
    repo.value = const WearableStatus(LinkState.active, true);
    await show(t, noop: true);
    await tap(t, 'Revocar consentimiento');
    expect(repo.calls, ['revoke']);
    expect(find.text('Vinculación revocada'), findsOneWidget);
  });
  testWidgets('vinculación pendiente recuperada al volver', (t) async {
    repo.value = const WearableStatus(LinkState.pending, true);
    await show(t);
    expect(find.text('Retomar vinculación'), findsOneWidget);
    expect(repo.calls, isEmpty);
  });
  testWidgets('servicio apagado', (t) async {
    repo.statusError = const ApiException(
        statusCode: 404, code: 'PROVIDER_DISABLED', message: '');
    await show(t);
    expect(find.text('Próximamente'), findsOneWidget);
    expect(repo.calls, isEmpty);
  });
  testWidgets('servicio temporalmente caído', (t) async {
    repo.statusError =
        const ApiException(statusCode: 503, code: 'UNAVAILABLE', message: '');
    await show(t);
    expect(find.textContaining('temporalmente'), findsOneWidget);
  });
}
