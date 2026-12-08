import 'dart:convert';
import 'dart:io';

import 'package:agecare_app/core/reminders/care_alarm.dart';
import 'package:agecare_app/core/reminders/reminder_sync_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

final _token = 'ars1_${'a' * 43}';

Map<String, dynamic> _entry(String kind, String id) =>
    {'kind': kind, 'id': id, 'at': '2026-12-03T12:00:00Z'};

/// Servidor local que registra cada solicitud y responde con [reply].
class _Server {
  _Server(this.reply);
  final Future<void> Function(HttpRequest request, Map<String, dynamic> body)
      reply;
  final requests = <({String path, String? auth, Map<String, dynamic> body})>[];
  late final HttpServer server;

  Future<_Server> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final text = await utf8.decoder.bind(request).join();
      final body = (jsonDecode(text) as Map).cast<String, dynamic>();
      requests.add((
        path: request.uri.path,
        auth: request.headers.value('authorization'),
        body: body,
      ));
      await reply(request, body);
      await request.response.close();
    });
    return this;
  }

  String get origin => 'http://127.0.0.1:${server.port}';
  Future<void> stop() => server.close(force: true);
}

Future<void> _json(HttpRequest request, int status, Object body) async {
  request.response
    ..statusCode = status
    ..headers.contentType = ContentType.json
    ..write(jsonEncode(body));
}

/// Responde confirmando cada círculo pedido con una actividad rastreada.
Future<void> _echo(HttpRequest request, Map<String, dynamic> body) async {
  final circles = (body['circles'] as List).cast<Map>();
  await _json(request, 200, {
    'circles': {
      for (final c in circles)
        c['id']: {
          'entries': [_entry('activity', 'act-${c['id']}')],
          'medications': false,
        }
    },
    'unavailable': <String>[],
  });
}

void main() {
  group('readReminderCalendar contra un servidor local', () {
    late _Server fake;
    tearDown(() => fake.stop());

    test('envía credencial y círculos rastreados y devuelve la agenda',
        () async {
      fake = await _Server(_echo).start();
      final result = await readReminderCalendar(fake.origin, _token, {
        'c1': ['a1', 'a2'],
        'c2': <String>[],
      });
      expect(fake.requests, hasLength(1));
      final sent = fake.requests.single;
      expect(sent.path, '/api/v1/reminder-sync/calendar');
      expect(sent.auth, 'Bearer $_token');
      expect(sent.body['circles'], [
        {
          'id': 'c1',
          'tracked': ['a1', 'a2']
        },
        {'id': 'c2', 'tracked': <String>[]},
      ]);
      expect(result.feeds.keys, {'c1', 'c2'});
      expect(result.feeds['c1']!.entries.single.reference, 'act-c1');
      expect(result.feeds['c1']!.medications, isFalse);
      expect(result.unavailable, isEmpty);
    });

    test('los círculos que el servidor rechaza quedan como no disponibles',
        () async {
      fake = await _Server((request, body) async {
        await _json(request, 200, {
          'circles': {
            'c1': {'entries': <Map>[], 'medications': true}
          },
          'unavailable': ['c2'],
        });
      }).start();
      final result = await readReminderCalendar(fake.origin, _token, {
        'c1': <String>[],
        'c2': <String>[],
      });
      expect(result.unavailable, {'c2'});
      expect(result.feeds.keys, ['c1']);
      expect(result.feeds['c1']!.medications, isTrue);
    });

    test('una agenda que no corresponde a lo pedido se rechaza', () async {
      fake = await _Server((request, body) async {
        await _json(request, 200, {
          'circles': {
            'otro': {'entries': <Map>[], 'medications': false}
          },
          'unavailable': <String>[],
        });
      }).start();
      await expectLater(
          readReminderCalendar(fake.origin, _token, {'c1': <String>[]}),
          throwsA(isA<FormatException>()));
    });

    for (final caso in [
      ('REMINDER_SYNC_REJECTED', false),
      ('REMINDER_SYNC_EXPIRED', true),
    ]) {
      test('401 ${caso.$1} se traduce a ReminderSyncRejected', () async {
        fake = await _Server((request, body) async {
          await _json(request, 401, {
            'error': {'code': caso.$1, 'message': 'No autorizado'}
          });
        }).start();
        await expectLater(
            readReminderCalendar(fake.origin, _token, {'c1': <String>[]}),
            throwsA(isA<ReminderSyncRejected>()
                .having((e) => e.expired, 'expired', caso.$2)));
      });
    }

    test('un 401 con otro código y un 500 se relanzan como DioException',
        () async {
      fake = await _Server((request, body) async {
        await _json(request, 401, {
          'error': {'code': 'INVALID_TOKEN', 'message': 'Sesión inválida'}
        });
      }).start();
      await expectLater(
          readReminderCalendar(fake.origin, _token, {'c1': <String>[]}),
          throwsA(isA<DioException>()));
      await fake.stop();

      fake = await _Server((request, body) async {
        await _json(request, 500, 'fallo');
      }).start();
      await expectLater(
          readReminderCalendar(fake.origin, _token, {'c1': <String>[]}),
          throwsA(isA<DioException>()
              .having((e) => e.response?.statusCode, 'status', 500)));
    });

    test('más de 60 círculos se parten en lotes de 60 con pausa entre ellos',
        () async {
      fake = await _Server(_echo).start();
      final tracked = {for (var i = 0; i < 61; i++) 'c$i': <String>[]};
      final clock = Stopwatch()..start();
      final result = await readReminderCalendar(fake.origin, _token, tracked);
      expect(fake.requests, hasLength(2));
      expect((fake.requests[0].body['circles'] as List), hasLength(60));
      expect((fake.requests[1].body['circles'] as List), hasLength(1));
      expect(result.feeds, hasLength(61));
      expect(clock.elapsed, greaterThanOrEqualTo(const Duration(seconds: 5)));
    }, timeout: const Timeout(Duration(seconds: 40)));
  });

  group('decodeReminderCalendar', () {
    test('ignora tipos de aviso desconocidos y conserva los válidos', () {
      final result = decodeReminderCalendar({
        'circles': {
          'c1': {
            'entries': [_entry('futuro', 'x'), _entry('control', 'k1')],
            'medications': false,
          }
        },
        'unavailable': <String>[],
      }, {
        'c1'
      });
      final entries = result.feeds['c1']!.entries;
      expect(entries, hasLength(1));
      expect(entries.single.kind, CareAlarmKind.control);
      expect(entries.single.reference, 'k1');
    });

    test('una toma sin permiso de medicamentos invalida toda la agenda', () {
      expect(
          () => decodeReminderCalendar({
                'circles': {
                  'c1': {
                    'entries': [_entry('dose', 'd1')],
                    'medications': false,
                  }
                },
                'unavailable': <String>[],
              }, {
                'c1'
              }),
          throwsA(isA<FormatException>()));
    });

    test('con permiso de medicamentos las tomas se aceptan', () {
      final result = decodeReminderCalendar({
        'circles': {
          'c1': {
            'entries': [_entry('dose', 'd1')],
            'medications': true,
          }
        },
        'unavailable': <String>[],
      }, {
        'c1'
      });
      expect(result.feeds['c1']!.entries.single.kind, CareAlarmKind.dose);
    });

    test('un círculo repetido entre agenda y no disponibles se rechaza', () {
      expect(
          () => decodeReminderCalendar({
                'circles': {
                  'c1': {'entries': <Map>[], 'medications': false}
                },
                'unavailable': ['c1'],
              }, {
                'c1'
              }),
          throwsA(isA<FormatException>()));
    });

    test('un círculo faltante respecto de lo esperado se rechaza', () {
      expect(
          () => decodeReminderCalendar({
                'circles': {
                  'c1': {'entries': <Map>[], 'medications': false}
                },
                'unavailable': <String>[],
              }, {
                'c1',
                'c2'
              }),
          throwsA(isA<FormatException>()));
    });
  });

  group('reminderSyncLease', () {
    test('acepta una credencial con el formato esperado y normaliza a UTC', () {
      final lease = reminderSyncLease('dueño', {
        'token': _token,
        'expires_at': '2026-12-03T10:00:00-03:00',
      });
      expect(lease.owner, 'dueño');
      expect(lease.token, _token);
      expect(lease.expires, DateTime.utc(2026, 12, 3, 13));
      expect(lease.expires.isUtc, isTrue);
    });

    for (final malo in [
      'ars1_corto',
      'ars2_${'a' * 43}',
      'ars1_${'a' * 42}!',
      'ars1_${'a' * 44}',
    ]) {
      test('rechaza la credencial inválida "$malo"', () {
        expect(
            () => reminderSyncLease('x', {
                  'token': malo,
                  'expires_at': '2026-12-03T10:00:00Z',
                }),
            throwsA(isA<FormatException>()));
      });
    }
  });

  group('SecureReminderSyncStore', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    test('sin nada guardado devuelve null', () async {
      expect(await SecureReminderSyncStore().read(), isNull);
    });

    test('guarda y recupera la credencial, y borra con null', () async {
      final store = SecureReminderSyncStore();
      final lease = (
        owner: 'dueño-1',
        token: _token,
        expires: DateTime.utc(2026, 12, 5, 8)
      );
      await store.write(lease);
      final read = await SecureReminderSyncStore().read();
      expect(read, isNotNull);
      expect(read!.owner, 'dueño-1');
      expect(read.token, _token);
      expect(read.expires, DateTime.utc(2026, 12, 5, 8));

      await store.write(null);
      expect(await store.read(), isNull);
    });

    test('el contenido guardado no se acepta si la credencial fue alterada',
        () async {
      FlutterSecureStorage.setMockInitialValues({
        'reminder_sync_credential_v1': jsonEncode({
          'owner': 'dueño-1',
          'token': 'ars1_manipulado',
          'expires_at': '2026-12-05T08:00:00Z',
        }),
      });
      await expectLater(
          SecureReminderSyncStore().read(), throwsA(isA<FormatException>()));
    });
  });

  test('ReminderSyncRejected conserva si la credencial venció', () {
    expect(const ReminderSyncRejected(expired: true).expired, isTrue);
    expect(const ReminderSyncRejected(expired: false).expired, isFalse);
  });
}
