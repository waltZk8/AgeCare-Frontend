import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/features/routine/data/routine_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _Sent {
  _Sent(this.method, this.path, this.query, this.body);
  final String method, path;
  final Map<String, dynamic> query;
  final Object? body;
}

/// Servidor simulado: guarda lo enviado y responde con [reply].
class _Adapter implements HttpClientAdapter {
  _Adapter(this.reply);
  (int, Object) Function(RequestOptions options) reply;
  final sent = <_Sent>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    sent.add(_Sent(options.method, options.path,
        Map.of(options.queryParameters), options.data));
    final (status, body) = reply(options);
    return ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: ['application/json']
    });
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _activityJson({
  String id = 'act-1',
  String status = 'pending',
  int version = 1,
  bool canEdit = true,
  bool canChange = true,
}) =>
    {
      'activity_id': id,
      'title': 'Paseo',
      'notes': 'Con compañía',
      'activity_date': '2026-12-03',
      'activity_time': '09:30',
      'status': status,
      'version': version,
      'can_edit': canEdit,
      'can_change_status': canChange,
    };

Map<String, dynamic> _dayJson({
  String timezone = 'America/Santiago',
  List<Map<String, dynamic>>? items,
  bool canEdit = true,
  bool hasMore = false,
}) =>
    {
      'timezone': timezone,
      'date': '2026-12-03',
      'items': items ?? [_activityJson()],
      'can_edit': canEdit,
      'has_more': hasMore,
    };

void main() {
  late _Adapter adapter;
  late ApiClient client;
  late ApiRoutineRepository repo;

  void useServer((int, Object) Function(RequestOptions) reply) =>
      adapter.reply = reply;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    adapter = _Adapter((_) => (200, _dayJson()));
    final dio = Dio(BaseOptions(baseUrl: 'http://api.invalid/api/v1'))
      ..httpClientAdapter = adapter;
    client = ApiClient(dioClient: dio);
    repo = ApiRoutineRepository(client);
    addTearDown(client.dispose);
  });

  group('ActivityInput y RoutineActivity', () {
    test('toJson recorta título y notas y usa los nombres del servidor', () {
      const input = ActivityInput(
          title: '  Caminar  ',
          notes: ' junto al parque\n',
          date: '2026-12-03',
          time: '10:15');
      expect(input.toJson(), {
        'title': 'Caminar',
        'notes': 'junto al parque',
        'activity_date': '2026-12-03',
        'activity_time': '10:15',
      });
    });

    test('fromJson lee la actividad y done solo es verdadero si está hecha',
        () {
      final pending = RoutineActivity.fromJson(_activityJson());
      expect(pending.id, 'act-1');
      expect(pending.title, 'Paseo');
      expect(pending.notes, 'Con compañía');
      expect(pending.date, '2026-12-03');
      expect(pending.time, '09:30');
      expect(pending.version, 1);
      expect(pending.canEdit, isTrue);
      expect(pending.canChangeStatus, isTrue);
      expect(pending.done, isFalse);
      expect(
          RoutineActivity.fromJson(_activityJson(status: 'done')).done, isTrue);
    });

    test('los permisos ausentes o no booleanos se leen como denegados', () {
      final json = _activityJson()
        ..remove('can_edit')
        ..['can_change_status'] = 'true';
      final activity = RoutineActivity.fromJson(json);
      expect(activity.canEdit, isFalse);
      expect(activity.canChangeStatus, isFalse);
    });
  });

  group('load', () {
    test('sin día pide la página al servidor y no envía la fecha', () async {
      final day = await repo.load('pac-1', null, 1, CancelToken());
      final sent = adapter.sent.single;
      expect(sent.method, 'GET');
      expect(sent.path, '/patients/pac-1/activities');
      expect(sent.query, {'page': 1});
      expect(day.date, '2026-12-03');
      expect(day.activities.single.title, 'Paseo');
      expect(day.canEdit, isTrue);
      expect(day.hasMore, isFalse);
    });

    test('con día y página los envía como on y page', () async {
      useServer((_) => (200, _dayJson(items: [], hasMore: true)));
      final day = await repo.load('pac-1', '2026-12-31', 3, CancelToken());
      expect(adapter.sent.single.query, {'on': '2026-12-31', 'page': 3});
      expect(day.activities, isEmpty);
      expect(day.hasMore, isTrue);
    });

    test('conserva el orden de las actividades recibidas y los permisos',
        () async {
      useServer((_) => (
            200,
            _dayJson(canEdit: false, items: [
              _activityJson(id: 'b', canEdit: false, canChange: false),
              _activityJson(id: 'a', status: 'done'),
            ])
          ));
      final day = await repo.load('pac-1', null, 1, CancelToken());
      expect(day.canEdit, isFalse);
      expect(day.activities.map((a) => a.id), ['b', 'a']);
      expect(day.activities.first.canEdit, isFalse);
      expect(day.activities.last.done, isTrue);
    });

    test('rechaza una zona horaria distinta de America/Santiago', () async {
      useServer((_) => (200, _dayJson(timezone: 'UTC')));
      await expectLater(repo.load('pac-1', null, 1, CancelToken()),
          throwsA(isA<FormatException>()));
    });

    test('un 403 se traduce a ApiException y avisa que se perdió el acceso',
        () async {
      useServer((_) => (
            403,
            {
              'error': {'code': 'FORBIDDEN', 'message': 'Sin permiso'}
            }
          ));
      final denied = <String>[];
      final sub = client.circleDenied.listen(denied.add);
      addTearDown(sub.cancel);
      await expectLater(
          repo.load('pac-1', null, 1, CancelToken()),
          throwsA(isA<ApiException>()
              .having((e) => e.statusCode, 'status', 403)
              .having((e) => e.code, 'code', 'FORBIDDEN')));
      await Future<void>.delayed(Duration.zero);
      expect(denied, ['pac-1']);
    });
  });

  group('create', () {
    test('envía el contenido recortado junto con el identificador del intento',
        () async {
      useServer((_) => (201, _activityJson(id: 'nueva')));
      final created = await repo.create(
          'pac-1',
          const ActivityInput(
              title: ' Té ',
              notes: ' con galletas ',
              date: '2026-12-04',
              time: '16:00'),
          'uuid-del-intento',
          CancelToken());
      final sent = adapter.sent.single;
      expect(sent.method, 'POST');
      expect(sent.path, '/patients/pac-1/activities');
      expect(sent.body, {
        'title': 'Té',
        'notes': 'con galletas',
        'activity_date': '2026-12-04',
        'activity_time': '16:00',
        'client_id': 'uuid-del-intento',
      });
      expect(created.id, 'nueva');
    });

    test('un 422 llega como ApiException con el detalle del campo', () async {
      useServer((_) => (
            422,
            {
              'error': {
                'code': 'VALIDATION_ERROR',
                'message': 'Datos inválidos',
                'details': [
                  {'field': 'body.title', 'message': 'Título obligatorio'}
                ]
              }
            }
          ));
      await expectLater(
          repo.create(
              'pac-1',
              const ActivityInput(
                  title: '', notes: '', date: '2026-12-04', time: '16:00'),
              'x',
              CancelToken()),
          throwsA(isA<ApiException>().having((e) => e.messageForField('title'),
              'mensaje del campo', 'Título obligatorio')));
    });
  });

  group('edit', () {
    test('envía la versión original para evitar sobrescribir cambios ajenos',
        () async {
      useServer((_) => (200, _activityJson(version: 4)));
      final original = RoutineActivity.fromJson(_activityJson(version: 3));
      final updated = await repo.edit(
          'pac-1',
          original,
          const ActivityInput(
              title: 'Paseo largo',
              notes: '',
              date: '2026-12-03',
              time: '11:00'),
          CancelToken());
      final sent = adapter.sent.single;
      expect(sent.method, 'PATCH');
      expect(sent.path, '/patients/pac-1/activities/act-1');
      expect(sent.body, {
        'title': 'Paseo largo',
        'notes': '',
        'activity_date': '2026-12-03',
        'activity_time': '11:00',
        'version': 3,
      });
      expect(updated.version, 4);
    });

    test('un 409 por cambio concurrente llega como ApiException 409', () async {
      useServer((_) => (
            409,
            {
              'error': {
                'code': 'ACTIVITY_CHANGED',
                'message': 'Otra persona cambió esta actividad.'
              }
            }
          ));
      await expectLater(
          repo.edit(
              'pac-1',
              RoutineActivity.fromJson(_activityJson()),
              const ActivityInput(
                  title: 'x', notes: '', date: '2026-12-03', time: '11:00'),
              CancelToken()),
          throwsA(isA<ApiException>()
              .having((e) => e.statusCode, 'status', 409)
              .having((e) => e.code, 'code', 'ACTIVITY_CHANGED')));
    });
  });

  group('changeStatus', () {
    for (final caso in [(true, 'done'), (false, 'pending')]) {
      test('marcar done=${caso.$1} envía "${caso.$2}" con la versión actual',
          () async {
        useServer((_) => (200, _activityJson(status: caso.$2, version: 6)));
        final result = await repo.changeStatus(
            'pac-1',
            RoutineActivity.fromJson(_activityJson(version: 5)),
            caso.$1,
            CancelToken());
        final sent = adapter.sent.single;
        expect(sent.method, 'PATCH');
        expect(sent.path, '/patients/pac-1/activities/act-1/status');
        expect(sent.body, {'status': caso.$2, 'version': 5});
        expect(result.done, caso.$1);
        expect(result.version, 6);
      });
    }

    test('una escritura aceptada avisa del cambio de cuidado del paciente',
        () async {
      useServer((_) => (200, _activityJson(status: 'done', version: 2)));
      final changes = <String>[];
      final sub = client.careChanges.listen(changes.add);
      addTearDown(sub.cancel);
      await repo.changeStatus('pac-1',
          RoutineActivity.fromJson(_activityJson()), true, CancelToken());
      await Future<void>.delayed(Duration.zero);
      expect(changes, ['pac-1']);
    });
  });

  group('verifyMembership', () {
    test('consulta la ficha del paciente', () async {
      useServer((_) => (200, {'patient_id': 'pac-1'}));
      await repo.verifyMembership('pac-1', CancelToken());
      expect(adapter.sent.single.method, 'GET');
      expect(adapter.sent.single.path, '/patients/pac-1');
    });

    test('un 404 se informa como ApiException para retirar la agenda',
        () async {
      useServer((_) => (
            404,
            {
              'error': {'code': 'NOT_FOUND', 'message': 'No existe'}
            }
          ));
      await expectLater(
          repo.verifyMembership('pac-1', CancelToken()),
          throwsA(
              isA<ApiException>().having((e) => e.statusCode, 'status', 404)));
    });

    test('una solicitud cancelada se traduce a un error de red', () async {
      final cancel = CancelToken()..cancel('salió de la pantalla');
      await expectLater(
          repo.verifyMembership('pac-1', cancel), throwsA(isA<ApiException>()));
    });
  });
}
