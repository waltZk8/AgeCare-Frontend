import 'dart:async';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/core_providers.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import 'clinical_file_cache.dart';

final clinicalFilesRepositoryProvider = Provider<ClinicalFilesRepository>(
    (ref) => ApiClinicalFilesRepository(ref.watch(apiClientProvider)));

abstract interface class ClinicalFilesRepository {
  Future<Map<String, dynamic>> list(
      String patient, String record, CancelToken cancel);
  Future<void> upload(String patient, String record, ChosenClinicalFile file,
      String clientId, int version, CancelToken cancel);
  Future<Uint8List> download(
      String patient, String record, String id, CancelToken cancel);
  Future<void> delete(String patient, String record, String id, int version,
      CancelToken cancel);
}

class ApiClinicalFilesRepository implements ClinicalFilesRepository {
  ApiClinicalFilesRepository(this.api);
  final ApiClient api;
  String path(String p, String r) => '/patients/$p/controls/$r/attachments';
  Future<T> _request<T>(
      CancelToken parent, Future<T> Function(CancelToken) action,
      {int seconds = 15}) async {
    final token = CancelToken();
    unawaited(parent.whenCancel.then((reason) => token.cancel(reason)));
    final timer = Timer(Duration(seconds: seconds),
        () => token.cancel('Tiempo de espera agotado'));
    try {
      return await action(token);
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status != null && error.response?.data is ResponseBody) {
        throw ApiException(
            statusCode: status,
            code: 'CLINICAL_FILE_ERROR',
            message: [401, 403, 404].contains(status)
                ? 'El archivo o el permiso ya no están disponibles para tu cuenta.'
                : 'No pudimos descargar el archivo. Reintenta.');
      }
      throw error.toApiException();
    } finally {
      timer.cancel();
    }
  }

  @override
  Future<Map<String, dynamic>> list(String p, String r, CancelToken c) =>
      _request(
          c,
          (token) async => (await api.dio
                  .get<Map<String, dynamic>>(path(p, r), cancelToken: token))
              .data!);
  @override
  Future<void> upload(String p, String r, ChosenClinicalFile file,
          String clientId, int version, CancelToken c) =>
      _request(c, (token) async {
        await api.dio.post(path(p, r),
            data: Stream.value(file.bytes),
            queryParameters: {
              'filename': file.name,
              'client_id': clientId,
              'version': version
            },
            options: Options(headers: {
              'Content-Type': 'application/octet-stream',
              'Content-Length': file.bytes.length
            }),
            cancelToken: token);
      }, seconds: 30);
  @override
  Future<Uint8List> download(String p, String r, String id, CancelToken c) =>
      _request(c, (token) async {
        final response = await api.dio.get<ResponseBody>('${path(p, r)}/$id',
            options: Options(responseType: ResponseType.stream),
            cancelToken: token);
        final body = response.data!;
        final output = BytesBuilder(copy: false);
        await for (final bytes in body.stream) {
          if (output.length + bytes.length > maxClinicalFile) {
            token.cancel();
            throw const FormatException('El archivo supera los 5 MB.');
          }
          output.add(bytes);
        }
        return output.takeBytes();
      });
  @override
  Future<void> delete(
          String p, String r, String id, int version, CancelToken c) =>
      _request(c, (token) async {
        await api.dio.delete('${path(p, r)}/$id',
            queryParameters: {'version': version}, cancelToken: token);
      });
}
