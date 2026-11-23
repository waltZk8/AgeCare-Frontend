import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agecare_app/core/diagnostics/app_diagnostics.dart';
import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/core/providers/core_providers.dart';
import 'package:agecare_app/core/storage/token_storage.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/elder_pairing/pairing_repository.dart';
import 'package:agecare_app/features/patients/presentation/providers/patients_providers.dart';

const _secret = '0123456789abcdefghijklmnopqrstuvwxyz_-ABCDE';
const _code = '012345678901';
const _link = 'agecare://pair?c=$_secret';
const _synthetic = 'elder-fixture@assisted.agecare.invalid';

class _MemoryTokens extends TokenStorage {
  Map<String, String>? tokens;

  @override
  Future<Map<String, String>?> readTokens() async => tokens;

  @override
  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    tokens = {'access_token': accessToken, 'refresh_token': refreshToken};
  }

  @override
  Future<void> clear() async => tokens = null;
}

class _FakeTransport implements HttpClientAdapter {
  bool rejectRedeem = false;
  final calls = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    calls.add(options);
    final (int status, Map<String, Object?> data) =
        switch ((options.method, options.path)) {
      ('POST', '/elder-pairings/redeem') when rejectRedeem => (
          400,
          {
            'error': {
              'code': 'INVALID_PAIRING',
              'message': _secret,
              'request_id': '58f6dd32-58df-4f43-8950-1130efff8c34',
            },
          }
        ),
      ('POST', '/elder-pairings/device') => (
          201,
          {
            'qr_link': 'agecare://elder-join?c=$_secret',
            'short_code': _code,
            'poll_token': 'P' * 43,
            'expires_at': '2026-01-02T12:15:00Z',
          }
        ),
      ('POST', '/patients/patient/elder-pairings/claim') => (
          200,
          {'message': 'OK'}
        ),
      ('POST', '/elder-pairings/redeem') ||
      ('POST', '/elder-pairings/device/poll') =>
        (
          200,
          {
            if (options.path.endsWith('/poll')) 'status': 'claimed',
            'user_id': 'elder-fixture',
            'session_id': 'session-fixture',
            'email': _synthetic,
            'role': null,
            'profile_role': 'elder',
            'email_verified': false,
            'confirmation_status': 'not_configured',
            'access_token': 'access-fixture',
            'refresh_token': 'refresh-fixture',
          }
        ),
      ('GET', '/users/me') => (
          200,
          {
            'user_id': 'elder-fixture',
            'full_name': 'Elena',
            'email': _synthetic,
            'profile_role': 'elder',
            'email_verified': false,
          }
        ),
      ('GET', '/patients') => (
          200,
          {
            'items': [
              {
                'patient_id': 'patient',
                'full_name': 'Elena',
                'birth_date': '1950-05-01',
                'role': 'elder',
                'is_owner': false,
              }
            ]
          }
        ),
      ('POST', '/patients/patient/elder-pairings') => (
          201,
          {
            'pairing_id': 'pairing-fixture',
            'link': _link,
            'short_code': _code,
            'expires_at': '2026-01-02T12:15:00Z',
          }
        ),
      ('GET', '/patients/patient/elder-pairings/current') => (
          200,
          {
            'status': 'redeemed',
            'expires_at': '2026-01-02T12:15:00Z',
            'redeemed_at': '2026-01-02T12:02:00Z',
          }
        ),
      ('GET', '/patients/patient/members') => (
          200,
          {
            'items': [
              {'role': 'elder', 'is_owner': false, 'full_name': 'Elena'}
            ]
          }
        ),
      ('DELETE', '/patients/patient/elder-pairings/current') ||
      ('DELETE', '/patients/patient/members/elder') =>
        (204, {}),
      _ => throw StateError('Unexpected mock request.'),
    };
    return ResponseBody.fromString(
        status == 204 ? '' : jsonEncode(data), status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType]
        });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('accepts only the exact AgeCare QR grammar and 12 ASCII digits', () {
    expect(readPairingQr(_link), _secret);
    for (final input in [
      '',
      _secret,
      'agecare://pair?c=',
      'agecare://pair?c=${_secret.substring(1)}',
      '${_link}A',
      'https://pair?c=$_secret',
      'agecare://other?c=$_secret',
      'agecare://pair/?c=$_secret',
      'agecare://user@pair?c=$_secret',
      'agecare://pair:80?c=$_secret',
      'agecare://pair?x=$_secret',
      'agecare://pair?%63=$_secret',
      'AGECARE://pair?c=$_secret',
      '$_link&x=1',
      '$_link&c=$_secret',
      '$_link#',
      ' $_link',
      '$_link\n',
      _link.replaceFirst('_', '+'),
    ]) {
      expect(readPairingQr(input), isNull);
    }
    expect(isPairingNumericCode(_code), isTrue);
    expect(isPairingNumericCode('0123 4567 8901'), isFalse);
    expect(isPairingNumericCode('٠١٢٣٤٥٦٧٨٩٠١'), isFalse);
  });

  test(
      'device endpoints keep the poll token private and the family session intact',
      () async {
    final tokens = _MemoryTokens();
    await tokens.saveTokens(
        accessToken: 'family-test', refreshToken: 'refresh-test');
    final transport = _FakeTransport();
    final dio = Dio(BaseOptions(baseUrl: 'https://local.invalid/api/v1'))
      ..httpClientAdapter = transport;
    final api = ApiClient(dioClient: dio, tokenStorage: tokens);
    addTearDown(api.dispose);
    final repo = ApiPairingRepository(api);
    final cancel = CancelToken();
    final grant = await repo.startDevice(cancel);
    final code = readDeviceQr(grant.link)!;
    expect(readDeviceQr(_link), isNull);
    expect(readDeviceQr('${grant.link}&x=1'), isNull);
    expect(grant.link, isNot(contains(grant.pollToken)));
    await repo.claimDevice('patient', code, cancel);
    final result = await repo.pollDevice(grant.pollToken, cancel);
    expect(result.session?.accessToken, 'access-fixture');
    expect(tokens.tokens?['access_token'], 'family-test');
    expect(transport.calls.map((c) => c.headers['Authorization']),
        [null, 'Bearer family-test', null]);
    expect(transport.calls.map((c) => c.data), [
      null,
      {'claim_code': code},
      {'poll_token': grant.pollToken}
    ]);
    expect(
        transport.calls.every((c) => c.uri.query.isEmpty && !c.followRedirects),
        isTrue);
  });

  test('owner operations match the documented methods and paths', () async {
    final tokens = _MemoryTokens();
    await tokens.saveTokens(
        accessToken: 'owner-access', refreshToken: 'owner-r');
    final transport = _FakeTransport();
    final dio = Dio(BaseOptions(baseUrl: 'https://local.invalid/api/v1'))
      ..httpClientAdapter = transport;
    final api = ApiClient(dioClient: dio, tokenStorage: tokens);
    addTearDown(api.dispose);
    final repo = ApiPairingRepository(api);
    final cancel = CancelToken();
    final issued = await repo.create('patient', cancel);
    expect(issued.groupedCode, '0123 4567 8901');
    expect(issued.link, _link);
    final current = await repo.current('patient', cancel);
    expect(current.status, PairingStatus.redeemed);
    expect(current.redeemedAt, DateTime.utc(2026, 1, 2, 12, 2));
    expect(await repo.hasElder('patient', cancel), isTrue);
    await repo.cancel('patient', cancel);
    await repo.removeElder('patient', cancel);
    expect(transport.calls, hasLength(5));
    expect(transport.calls.every((request) => request.data == null), isTrue);
    expect(
        transport.calls.every((request) =>
            request.headers['Authorization'] == 'Bearer owner-access'),
        isTrue);
    expect(transport.calls.first.followRedirects, isFalse);
  });

  test(
      'redeem uses public POST, saves only tokens, and enables the elder circle',
      () async {
    final tokens = _MemoryTokens();
    final transport = _FakeTransport();
    final dio = Dio(BaseOptions(baseUrl: 'https://local.invalid/api/v1'))
      ..httpClientAdapter = transport;
    final api = ApiClient(dioClient: dio, tokenStorage: tokens);
    final container = ProviderContainer(overrides: [
      apiClientProvider.overrideWithValue(api),
      tokenStorageProvider.overrideWithValue(tokens),
    ]);
    addTearDown(api.dispose);
    addTearDown(container.dispose);
    expect(await container.read(sessionProvider.future), isNull);
    await container
        .read(sessionProvider.notifier)
        .redeemPairing(_secret, CancelToken());
    final request = transport.calls.first;
    expect(request.data, {'code': _secret});
    expect(request.headers['Authorization'], isNull);
    expect(request.uri.query, isEmpty);
    expect(request.followRedirects, isFalse);
    expect(tokens.tokens, {
      'access_token': 'access-fixture',
      'refresh_token': 'refresh-fixture',
    });
    expect(
        transport.calls[1].headers['Authorization'], 'Bearer access-fixture');
    final user = container.read(sessionProvider).requireValue!;
    expect(user.isAssisted, isTrue);
    expect(user.emailVerified, isFalse);
    expect(user.fullName, 'Elena');
    final circles = await container.read(myPatientsProvider.future);
    expect(circles.single.id, 'patient');
    await api.expireSession();
    await Future<void>.delayed(Duration.zero);
    expect(container.read(sessionProvider).valueOrNull, isNull);
    expect(container.read(logoutNoticeProvider), assistedSessionNotice);
  });

  test('invalid redemption logs only status and request id', () async {
    AppDiagnostics.clear();
    addTearDown(AppDiagnostics.clear);
    final tokens = _MemoryTokens();
    await tokens.saveTokens(accessToken: 'leftover-token', refreshToken: 'r');
    final transport = _FakeTransport()..rejectRedeem = true;
    final dio = Dio(BaseOptions(baseUrl: 'https://local.invalid/api/v1'))
      ..httpClientAdapter = transport;
    final api = ApiClient(dioClient: dio, tokenStorage: tokens);
    addTearDown(api.dispose);
    final repo = ApiPairingRepository(api);
    await expectLater(
        repo.redeem(_secret, CancelToken()),
        throwsA(isA<ApiException>()
            .having((e) => e.code, 'code', 'INVALID_PAIRING')));
    expect(transport.calls.single.headers['Authorization'], isNull);
    final logged = jsonEncode(AppDiagnostics.events);
    expect(logged, contains('"status":400'));
    expect(logged, contains('58f6dd32-58df-4f43-8950-1130efff8c34'));
    expect(logged, isNot(contains(_secret)));
    expect(logged, isNot(contains(_link)));
    expect(logged, isNot(contains(_code)));
  });
}
