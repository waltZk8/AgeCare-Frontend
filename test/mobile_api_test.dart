import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/storage/token_storage.dart';
import 'package:agecare_app/features/patients/data/circle_repository.dart';
import 'package:agecare_app/features/auth/data/auth_repository.dart';
import 'package:agecare_app/core/domain/enums.dart';

class _Adapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions) reply;
  _Adapter(this.reply);
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? request,
          Future<void>? cancel) =>
      reply(options);
  @override
  void close({bool force = false}) {}
}

ResponseBody jsonReply(int code, Map<String, dynamic> data) =>
    ResponseBody.fromString(jsonEncode(data), code, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType]
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('dos 401 simultáneos rotan el refresh una sola vez', () async {
    final storage = TokenStorage();
    await storage.saveTokens(
        accessToken: 'old-access', refreshToken: 'old-refresh');
    var rotations = 0;
    final refresh = Dio(BaseOptions(baseUrl: 'https://qa.invalid'));
    refresh.httpClientAdapter = _Adapter((options) async {
      rotations++;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect((options.data as Map)['refresh_token'], 'old-refresh');
      return jsonReply(
          200, {'access_token': 'new-access', 'refresh_token': 'new-refresh'});
    });
    final http = Dio(BaseOptions(baseUrl: 'https://qa.invalid'));
    http.httpClientAdapter = _Adapter((options) async =>
        options.headers['Authorization'] == 'Bearer new-access'
            ? jsonReply(200, {'ok': true})
            : jsonReply(401, {
                'error': {'code': 'UNAUTHORIZED'}
              }));
    final client = ApiClient(
        tokenStorage: storage, dioClient: http, refreshClient: refresh);
    addTearDown(client.dispose);
    final results =
        await Future.wait([http.get('/patients'), http.get('/users/me')]);
    expect(results.every((r) => r.statusCode == 200), isTrue);
    expect(rotations, 1);
    expect(await storage.refreshToken, 'new-refresh');
  });

  test('un refresh tardío no restaura la sesión después de salir', () async {
    final storage = TokenStorage();
    await storage.saveTokens(accessToken: 'old', refreshToken: 'refresh');
    final started = Completer<void>();
    final finish = Completer<ResponseBody>();
    final refresh = Dio(BaseOptions(baseUrl: 'https://qa.invalid'));
    refresh.httpClientAdapter = _Adapter((_) {
      started.complete();
      return finish.future;
    });
    final http = Dio(BaseOptions(baseUrl: 'https://qa.invalid'));
    http.httpClientAdapter = _Adapter((_) async => jsonReply(401, {
          'error': {'code': 'UNAUTHORIZED'}
        }));
    final client = ApiClient(
        tokenStorage: storage, dioClient: http, refreshClient: refresh);
    addTearDown(client.dispose);
    final pending =
        expectLater(http.get('/patients'), throwsA(isA<DioException>()));
    await started.future;
    await client.clearLocalSession();
    finish.complete(jsonReply(
        200, {'access_token': 'late', 'refresh_token': 'late-refresh'}));
    await pending;
    expect(await storage.readTokens(), isNull);
  });

  test('un fallo transitorio al renovar no borra las credenciales', () async {
    final storage = TokenStorage();
    await storage.saveTokens(accessToken: 'old', refreshToken: 'refresh');
    final refresh = Dio(BaseOptions(baseUrl: 'https://qa.invalid'));
    refresh.httpClientAdapter = _Adapter((_) async => jsonReply(503, {}));
    final http = Dio(BaseOptions(baseUrl: 'https://qa.invalid'));
    http.httpClientAdapter = _Adapter((_) async => jsonReply(401, {
          'error': {'code': 'UNAUTHORIZED'}
        }));
    final client = ApiClient(
        tokenStorage: storage, dioClient: http, refreshClient: refresh);
    addTearDown(client.dispose);
    await expectLater(http.get('/patients'), throwsA(isA<DioException>()));
    expect(await storage.refreshToken, 'refresh');
  });

  test('un refresh rechazado elimina la sesión y avisa una sola vez', () async {
    final storage = TokenStorage();
    await storage.saveTokens(accessToken: 'old', refreshToken: 'invalid');
    final refresh = Dio(BaseOptions(baseUrl: 'https://qa.invalid'));
    refresh.httpClientAdapter = _Adapter((_) async => jsonReply(401, {}));
    final http = Dio(BaseOptions(baseUrl: 'https://qa.invalid'));
    http.httpClientAdapter = _Adapter((_) async => jsonReply(401, {}));
    final client = ApiClient(
        tokenStorage: storage, dioClient: http, refreshClient: refresh);
    addTearDown(client.dispose);
    final expired = client.sessionExpired.first;
    await expectLater(http.get('/patients'), throwsA(isA<DioException>()));
    await expired.timeout(const Duration(seconds: 2));
    expect(await storage.readTokens(), isNull);
  });

  test('salir sin conexión limpia el dispositivo sin fingir revocación remota',
      () async {
    final storage = TokenStorage();
    await storage.saveTokens(accessToken: 'old', refreshToken: 'refresh');
    final refresh = Dio(BaseOptions(baseUrl: 'https://qa.invalid'));
    refresh.httpClientAdapter = _Adapter((_) async => jsonReply(503, {}));
    final client = ApiClient(tokenStorage: storage, refreshClient: refresh);
    addTearDown(client.dispose);
    final result = await client.logoutRemote(await storage.readTokens());
    expect(result, isFalse);
    expect(await storage.readTokens(), isNull);
  });

  test('la invitación acepta códigos y rechaza una URL pegada', () {
    const token = 'abcdefghijklmnopqrstuvwxyz0123456789_ABC';
    const numericLongToken = '1234567890-1234567890-1234567890-1234567890';
    expect(CircleRepository.parseInvitation(token), token);
    expect(CircleRepository.parseInvitation(numericLongToken), numericLongToken);
    expect(CircleRepository.parseInvitation(' 1234 5678-9012 '), '123456789012');
    expect(
        () => CircleRepository.parseInvitation(
            'https://ejemplo.invalid/invitacion#$token'),
        throwsA(isA<FormatException>().having((error) => error.message,
            'mensaje', contains('código de invitación'))));
    expect(
        () => CircleRepository.parseInvitation('corto'), throwsFormatException);
  });

  test('la confirmación acepta códigos y rechaza una URL pegada', () {
    const token = 'abcdefghijklmnopqrstuvwxyz0123456789_ABC';
    const numericLongToken = '1234567890-1234567890-1234567890-1234567890';
    expect(AuthRepository.parseConfirmation(token), token);
    expect(AuthRepository.parseConfirmation(numericLongToken), numericLongToken);
    expect(AuthRepository.parseConfirmation(' 1234-5678 9012 '), '123456789012');
    expect(
        () => AuthRepository.parseConfirmation(
            'https://ejemplo.invalid/confirmar#$token'),
        throwsA(isA<FormatException>().having((error) => error.message,
            'mensaje', contains('código de confirmación'))));
  });

  test('la app usa la ruta numérica y solicita correos móviles sin enlace',
      () async {
    final storage = TokenStorage();
    await storage.saveTokens(
        accessToken: 'fixture-access', refreshToken: 'fixture-refresh');
    final paths = <String>[];
    final http = Dio(BaseOptions(baseUrl: 'https://qa.invalid'));
    http.httpClientAdapter = _Adapter((options) async {
      paths.add(options.path);
      if (options.path.endsWith('/verify-email-code')) {
        expect(options.headers['Authorization'], 'Bearer fixture-access');
        return jsonReply(200, {'user_id': 'fixture-user'});
      }
      expect(options.headers['X-AgeCare-Client'], 'mobile');
      return jsonReply(
          200,
          options.path.endsWith('/confirmation-email')
              ? {'confirmation_status': 'sent'}
              : {'delivery_status': 'sent'});
    });
    final client = ApiClient(tokenStorage: storage, dioClient: http);
    addTearDown(client.dispose);
    final auth = AuthRepository(apiClient: client, tokenStorage: storage);
    expect(await auth.resendConfirmation(), 'sent');
    expect(await auth.verifyEmail('123456789012'), 'fixture-user');
    await CircleRepository(client)
        .invite('fixture-patient', 'person@example.com', RoleType.caregiver);
    expect(paths.map((p) => p.split('/').last).toList(),
        ['confirmation-email', 'verify-email-code', 'invitations']);
  });
}
