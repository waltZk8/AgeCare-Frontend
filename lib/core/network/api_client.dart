import 'dart:async';
import '../diagnostics/app_diagnostics.dart';
import 'package:dio/dio.dart';
import '../config/app_config.dart';
import '../storage/token_storage.dart';
import 'api_exception.dart';

/// Cliente móvil: una sola renovación concurrente y respuestas ligadas a sesión.
/// Nunca registra cuerpos, contraseñas ni tokens.
class ApiClient {
  /// Un 404 en una ruta opcional puede indicar una versión anterior de la API.
  static const optionalEndpoint = 'optional_endpoint';

  final Dio dio;
  final Dio _refreshDio;
  final TokenStorage _tokenStorage;
  final _expired = StreamController<String?>.broadcast();
  final _careChanges = StreamController<String>.broadcast();
  final _circleDenied = StreamController<String>.broadcast();
  static final _careMutation =
      RegExp(r'^/patients/([^/]+)/(activities|controls|medications)(?:/|$)');
  Future<bool>? _refreshing;
  int _generation = 0;
  CancelToken _requests = CancelToken();
  static const _public = {
    '/auth/password/recovery',
    '/auth/password/reset',
    '/auth/register',
    '/auth/login',
    '/auth/refresh',
    '/auth/options',
    '/auth/verify-email',
    '/auth/logout',
    '/elder-pairings/redeem',
    '/elder-pairings/device',
    '/elder-pairings/device/poll',
  };

  ApiClient({TokenStorage? tokenStorage, Dio? dioClient, Dio? refreshClient})
      : _tokenStorage = tokenStorage ?? TokenStorage(),
        dio = dioClient ??
            Dio(BaseOptions(
                baseUrl: AppConfig.apiV1BaseUrl,
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 60),
                sendTimeout: const Duration(seconds: 20))),
        _refreshDio = refreshClient ??
            Dio(BaseOptions(
                baseUrl: AppConfig.apiV1BaseUrl,
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 20))) {
    dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) async {
        final generation = _generation;
        options.extra['session_generation'] = generation;
        if (!_isPublic(options.path)) {
          options.cancelToken ??= _requests;
          final String? token;
          try {
            token = await _tokenStorage.accessToken;
          } catch (_) {
            handler.reject(DioException(
                requestOptions: options, error: ApiException.network()));
            return;
          }
          if (generation != _generation) {
            handler.reject(DioException(
                requestOptions: options,
                type: DioExceptionType.cancel,
                message: 'La sesión cambió.'));
            return;
          }
          if (token != null) options.headers['Authorization'] = 'Bearer $token';
        }
        handler.next(options);
      },
      onResponse: (response, handler) {
        if (!_isPublic(response.requestOptions.path) &&
            response.requestOptions.extra['session_generation'] !=
                _generation) {
          handler.reject(DioException(
              requestOptions: response.requestOptions,
              type: DioExceptionType.cancel,
              message: 'La sesión cambió.'));
          return;
        }
        final request = response.requestOptions;
        if (['POST', 'PATCH', 'DELETE'].contains(request.method) &&
            (response.statusCode ?? 0) < 300) {
          final patient =
              _careMutation.firstMatch(Uri.parse(request.path).path)?.group(1);
          if (patient != null && !_careChanges.isClosed) {
            _careChanges.add(patient);
          }
        }
        handler.next(response);
      },
      onError: (error, handler) async {
        final request = error.requestOptions;
        final status = error.response?.statusCode;
        if (status == 403 ||
            status == 404 && request.extra[optionalEndpoint] != true) {
          final match = RegExp(r'^/patients/([^/]+)(?:/|$)')
              .firstMatch(Uri.parse(request.path).path);
          if (match != null && !_circleDenied.isClosed) {
            _circleDenied.add(match.group(1)!);
          }
        }
        final generation = request.extra['session_generation'];
        if (error.response?.statusCode == 401 &&
            !_isPublic(request.path) &&
            request.extra['agecare_retried'] != true &&
            generation == _generation) {
          final code = _errorCode(error);
          if (code == 'SESSION_SUPERSEDED') {
            await expireSession(code: code);
          }
          final renewed = code != 'SESSION_SUPERSEDED' && await _refreshOnce();
          if (renewed && generation == _generation) {
            request.extra['agecare_retried'] = true;
            try {
              handler.resolve(await dio.fetch(request));
              return;
            } on DioException catch (retryError) {
              handler.next(retryError);
              return;
            }
          }
        }
        final response = error.response;
        final data = response?.data;
        final apiError = data is Map<String, dynamic>
            ? ApiException.fromResponse(response?.statusCode ?? 0, data)
            : error.type == DioExceptionType.connectionTimeout ||
                    error.type == DioExceptionType.receiveTimeout ||
                    error.type == DioExceptionType.sendTimeout
                ? ApiException.timeout()
                : ApiException.network();
        if (error.type != DioExceptionType.cancel) {
          AppDiagnostics.record(DiagnosticKind.apiError,
              status: apiError.statusCode, requestId: apiError.requestId);
        }
        handler.next(error.copyWith(error: apiError));
      },
    ));
  }

  String? _errorCode(DioException error) {
    final body = error.response?.data;
    final detail = body is Map ? body['error'] : null;
    final code = detail is Map ? detail['code'] : null;
    return code is String ? code : null;
  }

  bool _isPublic(String path) => _public.contains(Uri.parse(path).path);
  Stream<String?> get sessionExpired => _expired.stream;
  Stream<String> get careChanges => _careChanges.stream;
  Stream<String> get circleDenied => _circleDenied.stream;

  Future<void> clearLocalSession() async {
    AppDiagnostics.clear();
    _generation++;
    _requests.cancel('La sesión cambió.');
    _requests = CancelToken();
    await _tokenStorage.clear();
  }

  Future<void> expireSession({String? code}) async {
    await clearLocalSession();
    if (!_expired.isClosed) _expired.add(code);
  }

  Future<bool> _refreshOnce() => _refreshing ??= _rotate().whenComplete(() {
        _refreshing = null;
      });

  Future<bool> _rotate() async {
    final generation = _generation;
    try {
      final tokens = await _tokenStorage.readTokens();
      if (generation != _generation) return false;
      if (tokens == null) {
        await expireSession();
        return false;
      }
      final Response<Map<String, dynamic>> result;
      try {
        result = await _refreshDio.post<Map<String, dynamic>>('/auth/refresh',
            data: {'refresh_token': tokens['refresh_token']});
      } on DioException catch (error) {
        if (generation == _generation &&
            (error.response?.statusCode == 401 ||
                error.response?.statusCode == 403)) {
          await expireSession(code: _errorCode(error));
        }
        return false;
      }
      if (generation != _generation) return false;
      final access = result.data?['access_token'];
      final refresh = result.data?['refresh_token'];
      if (access is! String ||
          access.isEmpty ||
          refresh is! String ||
          refresh.isEmpty) {
        return false;
      }
      await _tokenStorage.saveTokens(
          accessToken: access, refreshToken: refresh);
      // Si se cerró la sesión durante la escritura, clear() quedó en cola después.
      return generation == _generation;
    } catch (_) {
      // Storage failures also leave restoration uncertain, without expiring it.
      return false;
    }
  }

  Future<bool> logoutRemote(Map<String, String>? tokens) async {
    await clearLocalSession();
    if (tokens == null) return true;
    final cancel = CancelToken();
    try {
      await _refreshDio
          .post('/auth/logout',
              data: {'refresh_token': tokens['refresh_token']},
              cancelToken: cancel,
              options: Options(headers: {
                'Authorization': 'Bearer ${tokens['access_token']}'
              }))
          .timeout(const Duration(seconds: 3), onTimeout: () {
        cancel.cancel();
        throw TimeoutException('Cierre remoto sin confirmar');
      });
      return true;
    } on DioException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  void dispose() {
    _requests.cancel();
    dio.close();
    _refreshDio.close();
    _expired.close();
    _careChanges.close();
    _circleDenied.close();
  }
}
