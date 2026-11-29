import 'package:dio/dio.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/storage/token_storage.dart';
import '../domain/auth_result_model.dart';
import '../domain/session_user.dart';
import '../../../core/domain/enums.dart';

/// Autenticación móvil contra la API actual: registro, acceso, sesión y correo.
class AuthRepository {
  final ApiClient _apiClient;
  final TokenStorage _tokenStorage;

  AuthRepository(
      {required ApiClient apiClient, required TokenStorage tokenStorage})
      : _apiClient = apiClient,
        _tokenStorage = tokenStorage;

  /// Acepta el código nuevo y los enlaces ya enviados por la versión web.
  static String parseConfirmation(String input) {
    var token = input.trim();
    final url = Uri.tryParse(token);
    if (url != null && url.hasScheme) {
      if (url.scheme != 'https' ||
          url.host != 'agecarevercelmvp.vercel.app' ||
          url.userInfo.isNotEmpty ||
          (url.path != '/conectado/' && url.path != '/conectado')) {
        throw const FormatException('Pega un enlace de AgeCare o su código.');
      }
      token = Uri.splitQueryString(url.fragment)['confirmar'] ?? '';
    }
    if (RegExp(r'^[0-9\s-]+$').hasMatch(token)) {
      token = token.replaceAll(RegExp(r'[\s-]'), '');
    }
    if (!RegExp(r'^[0-9]{12}$|^[A-Za-z0-9_-]{32,128}$').hasMatch(token)) {
      throw const FormatException('El código de confirmación no es válido.');
    }
    return token;
  }

  Future<SessionUser?> restore() async {
    if (await _tokenStorage.refreshToken == null) return null;
    try {
      return await currentUser();
    } on ApiException {
      // Only the refresh flow (or a local sign-out) removes a confirmed session.
      if (await _tokenStorage.refreshToken == null) return null;
      rethrow;
    }
  }

  Future<SessionUser> currentUser() => guardApiCall(() async {
        final response = await _apiClient.dio.get('/users/me');
        return SessionUser.fromJson(response.data as Map<String, dynamic>);
      });

  Future<SessionUser> login(String email, String password) =>
      guardApiCall(() async {
        final response = await _apiClient.dio.post('/auth/login',
            data: {'email': email.trim(), 'password': password});
        final result =
            AuthResultModel.fromJson(response.data as Map<String, dynamic>);
        await _tokenStorage.saveTokens(
            accessToken: result.accessToken, refreshToken: result.refreshToken);
        return currentUser();
      });

  Future<SessionUser> adoptAssistedSession(
      AuthResultModel result, CancelToken cancel) async {
    if (!SessionUser.isAssistedIdentity(result.profile, result.email) ||
        result.userId.isEmpty ||
        result.accessToken.isEmpty ||
        result.refreshToken.isEmpty ||
        cancel.isCancelled) {
      throw StateError('Sesión asistida inválida.');
    }

    try {
      await _tokenStorage.saveTokens(
          accessToken: result.accessToken, refreshToken: result.refreshToken);
      final user = await guardApiCall(() async {
        final profile = await _apiClient.dio
            .get<Map<String, dynamic>>('/users/me', cancelToken: cancel);
        return SessionUser.fromJson(profile.data!);
      }).onError<ApiException>((error, stack) {
        if (cancel.isCancelled ||
            (error.statusCode != 0 && error.statusCode < 500)) {
          throw error;
        }
        // El canje ya emitió la sesión. El nombre se recupera al restaurarla.
        return SessionUser(
          id: result.userId,
          fullName: 'Adulto mayor',
          email: result.email,
          profile: result.profile,
          emailVerified: false,
        );
      });
      if (cancel.isCancelled || user.id != result.userId || !user.isAssisted) {
        throw StateError('No se pudo comprobar la sesión asistida.');
      }
      return user;
    } catch (_) {
      await _apiClient.clearLocalSession();
      rethrow;
    }
  }

  Future<bool> logout() async {
    final tokens = await _tokenStorage.readTokens();
    return _apiClient.logoutRemote(tokens);
  }

  Future<String> resendConfirmation() => guardApiCall(() async {
        final response = await _apiClient.dio.post('/auth/confirmation-email',
            options: Options(headers: {'X-AgeCare-Client': 'mobile'}));
        return (response.data as Map<String, dynamic>)['confirmation_status']
            as String;
      });

  Future<String> verifyEmail(String token) => guardApiCall(() async {
        final path = RegExp(r'^[0-9]{12}$').hasMatch(token)
            ? '/auth/verify-email-code'
            : '/auth/verify-email';
        final response =
            await _apiClient.dio.post(path, data: {'token': token.trim()});
        return (response.data as Map<String, dynamic>)['user_id'] as String;
      });

  /// POST /api/v1/auth/register
  ///
  /// Crea la cuenta con el perfil elegido y persiste sus tokens.
  /// La adhesión a un círculo se confirma después, desde la invitación.
  Future<AuthResultModel> register({
    required String fullName,
    required String email,
    required String password,
    String? phone,
    String locale = 'es',
    RoleType profile = RoleType.family,
  }) {
    return guardApiCall(() async {
      final response = await _apiClient.dio.post('/auth/register',
          options: Options(headers: {'X-AgeCare-Client': 'mobile'}),
          data: {
            'full_name': fullName,
            'email': email,
            'password': password,
            if (phone != null && phone.isNotEmpty) 'phone': phone,
            'locale': locale,
            'profile_role': profile.apiValue,
          });

      final result =
          AuthResultModel.fromJson(response.data as Map<String, dynamic>);
      await _tokenStorage.saveTokens(
        accessToken: result.accessToken,
        refreshToken: result.refreshToken,
      );
      return result;
    });
  }
}
