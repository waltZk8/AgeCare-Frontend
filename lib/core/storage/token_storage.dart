import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Almacenamiento seguro de los tokens de sesión.
///
/// Usa `flutter_secure_storage` (Keychain en iOS, Keystore en Android con
/// `encryptedSharedPreferences` habilitado) — nunca `SharedPreferences` ni
/// almacenamiento plano, tal como exige la Documentación de Seguridad
/// (sección 2.3, verificada contra el código real de agecare_app/lib/core).
class TokenStorage {
  final FlutterSecureStorage _storage;

  TokenStorage({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  static const _accessTokenKey = 'agecare_access_token';
  static const _refreshTokenKey = 'agecare_refresh_token';
  static const _sessionKey = 'agecare_session_v2';
  Future<void> _pendingWrite = Future.value();

  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _pendingWrite.then((_) => action());
    _pendingWrite =
        result.then<void>((_) {}, onError: (Object error, StackTrace stack) {});
    return result;
  }

  Future<Map<String, String>?> readTokens() => _serial(() async {
        final raw = await _storage.read(key: _sessionKey);
        if (raw != null) {
          final data = jsonDecode(raw) as Map<String, dynamic>;
          return {
            'access_token': data['access_token'] as String,
            'refresh_token': data['refresh_token'] as String
          };
        }
        final access = await _storage.read(key: _accessTokenKey);
        final refresh = await _storage.read(key: _refreshTokenKey);
        return access == null || refresh == null
            ? null
            : {'access_token': access, 'refresh_token': refresh};
      });

  Future<void> saveTokens(
      {required String accessToken, required String refreshToken}) async {
    // Una escritura evita guardar una pareja parcialmente rotada.
    await _serial(() => _storage.write(
        key: _sessionKey,
        value: jsonEncode({
          'access_token': accessToken,
          'refresh_token': refreshToken,
        })));
  }

  Future<String?> get accessToken async =>
      (await readTokens())?['access_token'];

  Future<String?> get refreshToken async =>
      (await readTokens())?['refresh_token'];

  /// Limpia la sesión local (logout, o refresh fallido — ver ApiClient).
  Future<void> clear() async {
    await _serial(() async {
      await _storage.delete(key: _sessionKey);
      await _storage.delete(key: _accessTokenKey);
      await _storage.delete(key: _refreshTokenKey);
    });
  }
}
