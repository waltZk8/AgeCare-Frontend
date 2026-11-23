import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/features/wearable/spike_connector.dart';
import 'package:agecare_app/features/wearable/wearable_card.dart';
import 'package:agecare_app/features/wearable/wearable_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeRepo implements WearableRepository {
  WearableStatus value = const WearableStatus(LinkState.notLinked, false);
  ApiException? statusError, grantError;
  final calls = <String>[];
  @override
  Future<WearableStatus> status() async {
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
    value = const WearableStatus(LinkState.pending, true);
  }

  @override
  Future<SpikeCredentials> connection() async {
    calls.add('connection');
    return const SpikeCredentials(42, 'opaque', 'fixture');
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
    payload['signature'] = '';
    await expectLater(repo.connection(), throwsFormatException);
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
                        key: ValueKey('patient'),
                        patientId: 'patient',
                        patientName: 'Paciente de prueba'))))));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text));
    await t.tap(find.text(text));
    await t.pumpAndSettle();
  }

  testWidgets('consentimiento, sesión y confirmación del servidor', (t) async {
    await show(t);
    await tap(t, 'Autorizar el uso de estos datos');
    expect(find.text('Política aceptada: test-v2'), findsOneWidget);
    await tap(t, 'Vincular reloj');
    expect(repo.calls, ['grant', 'link', 'connection']);
    expect(connector.received?.endUserId, 'opaque');
    expect(connector.received?.applicationId, 42);
    expect(connector.received?.signature, 'fixture');
    expect(find.text('Pendiente de confirmación'), findsOneWidget);
    repo.value = const WearableStatus(LinkState.active, true);
    await tap(t, 'Actualizar estado del reloj');
    expect(find.text('Reloj conectado'), findsOneWidget);
    await tap(t, 'Sincronizar lecturas');
    expect(repo.calls, ['grant', 'link', 'connection', 'connection']);
  });
  testWidgets('permiso denegado permite recuperar el estado pendiente',
      (t) async {
    repo.value = const WearableStatus(LinkState.pending, true);
    connector.error = RealSpikeConnector.denied;
    await show(t);
    await tap(t, 'Retomar vinculación');
    expect(find.text(RealSpikeConnector.denied.message), findsOneWidget);
    expect(find.text('Reloj conectado'), findsNothing);
    await tap(t, 'Actualizar estado del reloj');
    expect(find.text('Retomar vinculación'), findsOneWidget);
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
