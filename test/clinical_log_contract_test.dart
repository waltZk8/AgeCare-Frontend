import 'dart:convert';
import 'dart:typed_data';
import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/features/controls/data/controls_repository.dart';
import 'package:agecare_app/features/controls/data/clinical_files_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class ContractHttp implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  int status = 200;
  Map<String, dynamic> response = {
    'items': <dynamic>[],
    'can_edit': true,
    'has_more': false
  };
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? requestStream,
      Future<void>? cancelFuture) async {
    requests.add(o);
    return ResponseBody.fromString(jsonEncode(response), status, headers: {
      Headers.contentTypeHeader: ['application/json']
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test('servidor anterior conserva creación sin campos nuevos', () async {
    final http = ContractHttp();
    final api = ApiClient(
        dioClient: Dio(BaseOptions(baseUrl: 'https://qa.invalid/api/v1'))
          ..httpClientAdapter = http);
    addTearDown(api.dispose);
    final repo = ApiControlsRepository(api);
    final page = await repo.load('p', 1, CancelToken());
    expect(page.clinicalLog, isFalse);
    await repo.save('p', '2026-12-01', 'QA', null, CancelToken());
    expect(
        http.requests.last.data, {'control_date': '2026-12-01', 'notes': 'QA'});
    http.response = {
      'items': [],
      'can_edit': true,
      'has_more': false,
      'clinical_log': true
    };
    expect((await repo.load('p', 1, CancelToken(), kind: 'exam')).clinicalLog,
        isTrue);
    expect(http.requests.last.queryParameters['kind'], 'exam');
    await repo.save('p', '2026-12-01', 'QA', null, CancelToken(),
        kind: 'exam', clinicalLog: true);
    expect((http.requests.last.data as Map)['kind'], 'exam');
  });
  test('descarga rechazada conserva estado HTTP para retirar acceso en UI',
      () async {
    final http = ContractHttp()..status = 403;
    final api = ApiClient(
        dioClient: Dio(BaseOptions(baseUrl: 'https://qa.invalid/api/v1'))
          ..httpClientAdapter = http);
    addTearDown(api.dispose);
    await expectLater(
        ApiClinicalFilesRepository(api).download('p', 'r', 'f', CancelToken()),
        throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'status', 403)));
  });
}
