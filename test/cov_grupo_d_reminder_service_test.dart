import 'dart:async';
import 'dart:convert';

import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/core/providers/core_providers.dart';
import 'package:agecare_app/core/reminders/care_alarm.dart';
import 'package:agecare_app/core/reminders/local_notices.dart';
import 'package:agecare_app/core/reminders/reminder_service.dart';
import 'package:agecare_app/core/reminders/reminder_sync_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/reminder_fakes.dart';

const _localChannel =
    MethodChannel('dexterous.com/flutter/local_notifications');
final _token = 'ars1_${'a' * 43}';

// ---------------------------------------------------------------------------
// Dobles
// ---------------------------------------------------------------------------

class _AlarmPort extends FakeReminderPort implements CareAlarmPort {
  final phases = <int, String>{};
  int rearms = 0;
  @override
  bool get supportsAlarm => true;
  @override
  Future<bool> unreviewedChannelEnabled() async => true;
  @override
  Future<Map<int, String>> alarmPhases() async => Map.of(phases);
  @override
  Future<void> rearmAlarms() async => rearms++;
  @override
  Future<void> scheduleAlarm(int id, DateTime utc, {bool test = false}) async {
    await schedule(id, utc);
    phases[id] = 'scheduled';
  }

  @override
  Future<void> cancel(int id) async {
    await super.cancel(id);
    phases.remove(id);
  }
}

class _AskingPort extends FakeReminderPort {
  int asked = 0;
  @override
  Future<bool> permission() {
    asked++;
    return super.permission();
  }
}

class _Sync implements ReminderSyncStore {
  ReminderSyncLease? value;
  @override
  Future<ReminderSyncLease?> read() async => value;
  @override
  Future<void> write(ReminderSyncLease? next) async => value = next;
}

ReminderSyncLease _lease(String owner, DateTime expires) =>
    (owner: owner, token: _token, expires: expires);

CareAlarmEntry _entry(String id, DateTime at,
        [CareAlarmKind kind = CareAlarmKind.activity]) =>
    CareAlarmEntry(kind, id, at);

class _Native {
  final calls = <String>[];
  final args = <String, List<Object?>>{};
  final replies = <String, Object? Function(Object? arguments)>{};

  Object? handle(String prefix, MethodCall call, Object? fallback) {
    final key = '$prefix:${call.method}';
    calls.add(key);
    (args[key] ??= []).add(call.arguments);
    final reply = replies[key];
    return reply == null ? fallback : reply(call.arguments);
  }

  int count(String key) => calls.where((c) => c == key).length;
  List<Map> argsOf(String key) => (args[key] ?? []).cast<Map>();
}

_Native _installNative() {
  final native = _Native();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
      _localChannel,
      (call) async => native.handle(
          'local',
          call,
          switch (call.method) {
            'initialize' ||
            'requestNotificationsPermission' ||
            'requestPermissions' ||
            'areNotificationsEnabled' ||
            'openAppNotificationSettings' ||
            'canScheduleExactNotifications' ||
            'requestExactAlarmsPermission' =>
              true,
            'getNotificationChannels' ||
            'pendingNotificationRequests' ||
            'getActiveNotifications' =>
              <Object?>[],
            'checkPermissions' => {'isEnabled': true},
            _ => null,
          }));
  messenger.setMockMethodCallHandler(
      AndroidCareAlarms.channel,
      (call) async => native.handle(
          'alarm',
          call,
          switch (call.method) {
            'tryLock' || 'permitted' || 'unreviewedChannelEnabled' => true,
            'phases' => <String, String>{},
            'pending' => <int>[],
            _ => null,
          }));
  addTearDown(() {
    messenger.setMockMethodCallHandler(_localChannel, null);
    messenger.setMockMethodCallHandler(AndroidCareAlarms.channel, null);
  });
  return native;
}

_Native _asAndroid() {
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  AndroidFlutterLocalNotificationsPlugin.registerWith();
  return _installNative();
}

_Native _asIos() {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  IOSFlutterLocalNotificationsPlugin.registerWith();
  return _installNative();
}

Map<String, Object?> _channel(String id, Importance importance) => {
      'id': id,
      'name': id,
      'description': null,
      'groupId': null,
      'showBadge': true,
      'importance': importance.value,
      'bypassDnd': false,
      'playSound': true,
      'enableLights': false,
      'enableVibration': false,
      'vibrationPattern': null,
      'ledColor': 0,
      'audioAttributesUsage': 5,
    };

ApiClient _client(Object? Function(RequestOptions) answer,
    [List<RequestOptions>? seen]) {
  final dio = Dio();
  dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
    seen?.add(request);
    final data = answer(request);
    if (data is int) {
      handler.reject(DioException(
          requestOptions: request,
          response: Response(requestOptions: request, statusCode: data)));
    } else {
      handler.resolve(
          Response(requestOptions: request, statusCode: 200, data: data));
    }
  }));
  final client = ApiClient(dioClient: dio);
  addTearDown(client.dispose);
  return client;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  final now = DateTime.utc(2026, 11, 30, 10);

  // -------------------------------------------------------------------------
  group('credencial de agenda en segundo plano', () {
    late FakeReminderPort port;
    late MemoryReminders store;
    late _Sync sync;
    late List<String> issued;
    late List<bool> works;
    late DateTime clock;
    Object? issueError;
    Completer<ReminderSyncLease?>? issuing;
    ReminderSyncLease? Function(String owner) nextLease =
        (owner) => _lease(owner, now.add(const Duration(days: 3)));

    setUp(() {
      port = FakeReminderPort();
      store = MemoryReminders();
      sync = _Sync();
      issued = [];
      works = [];
      clock = now;
      issueError = null;
      issuing = null;
      nextLease = (owner) => _lease(owner, now.add(const Duration(days: 3)));
    });

    ReminderService build() {
      final service = ReminderService(
        port: port,
        store: store,
        syncStore: sync,
        now: () => clock,
        load: (_) async => [],
        loadEntries: (_, __) async => (
          entries: [_entry('one', now.add(const Duration(minutes: 30)))],
          medications: false
        ),
        issueSync: (owner) async {
          issued.add(owner);
          final failure = issueError;
          if (failure != null) throw failure;
          final pending = issuing;
          if (pending != null) return pending.future;
          return nextLease(owner);
        },
        reminderWork: (enabled) async => works.add(enabled),
      );
      addTearDown(service.dispose);
      return service;
    }

    test('al activar emite la credencial, la guarda y arma el trabajo',
        () async {
      final service = build();
      await service.bind('qa');
      await service.enable('circle');
      await pumpEventQueue();
      expect(issued, ['qa']);
      expect(sync.value?.owner, 'qa');
      expect(sync.value?.token, _token);
      expect(works, [true]);

      // Cambiar de cuenta borra la credencial y detiene el trabajo.
      await service.bind('otra');
      expect(sync.value, isNull);
      expect(works.last, isFalse);
    });

    test('una credencial con más de 12 horas no se pide de nuevo', () async {
      sync.value = _lease('qa', now.add(const Duration(days: 2)));
      final service = build();
      await service.bind('qa');
      await service.enable('circle');
      await pumpEventQueue();
      expect(issued, isEmpty);
      expect(works, [true]);
    });

    test('si el servidor no emite credencial no insiste antes de un minuto',
        () async {
      sync.value = _lease('qa', now.add(const Duration(hours: 2)));
      nextLease = (_) => null;
      final service = build();
      await service.bind('qa');
      await service.enable('circle');
      await pumpEventQueue();
      expect(issued, ['qa']);
      expect(sync.value?.expires, now.add(const Duration(hours: 2)));
      expect(works, isEmpty);

      await service.reconcileAll();
      await pumpEventQueue();
      expect(issued, hasLength(1));

      clock = now.add(const Duration(minutes: 2));
      await service.reconcileAll();
      await pumpEventQueue();
      expect(issued, hasLength(2));
    });

    test('una credencial de otra cuenta no se guarda ni arma el trabajo',
        () async {
      nextLease = (_) => _lease('otra', now.add(const Duration(days: 3)));
      final service = build();
      await service.bind('qa');
      await service.enable('circle');
      await pumpEventQueue();
      expect(issued, ['qa']);
      expect(sync.value, isNull);
      expect(works, isEmpty);
    });

    test('sin permiso de avisos no se emite ninguna credencial', () async {
      port.granted = false;
      final service = build();
      await service.bind('qa');
      final result = await service.enable('circle');
      await pumpEventQueue();
      expect(result.permitted, isFalse);
      expect(issued, isEmpty);
      expect(sync.value, isNull);
    });

    test('un fallo al emitir no rompe la activación y se reintenta luego',
        () async {
      issueError = ApiException.network();
      final service = build();
      await service.bind('qa');
      final result = await service.enable('circle');
      await pumpEventQueue();
      expect(result.scheduled, 1);
      expect(sync.value, isNull);

      issueError = null;
      clock = now.add(const Duration(minutes: 2));
      await service.reconcileAll();
      await pumpEventQueue();
      expect(issued, hasLength(2));
      expect(sync.value?.owner, 'qa');
      expect(works, [true]);
    });

    test('si cambia la cuenta mientras se emite, la credencial se descarta',
        () async {
      issuing = Completer<ReminderSyncLease?>();
      final service = build();
      await service.bind('qa');
      await service.enable('circle');
      await pumpEventQueue();
      expect(issued, ['qa']);

      await service.bind('otra');
      issuing!.complete(_lease('qa', now.add(const Duration(days: 3))));
      await pumpEventQueue();
      expect(sync.value, isNull);
      expect(works, isNot(contains(true)));
      expect(issued, ['qa']);
    });

    test(
        'si el servidor retira un círculo, el trabajo en segundo plano termina '
        'sin credencial ni avisos', () async {
      final service = ReminderService(
        port: port,
        store: store,
        syncStore: sync,
        now: () => clock,
        load: (_) async => [],
        loadEntries: (_, __) async => (
          entries: [_entry('one', now.add(const Duration(minutes: 30)))],
          medications: false
        ),
      );
      addTearDown(service.dispose);
      await service.bind('qa');
      await service.enable('circle');
      expect(port.scheduled, hasLength(1));
      sync.value = _lease('qa', now.add(const Duration(days: 1)));

      final done = await service.syncInBackground((_, __) async =>
          (feeds: <String, CareAlarmFeed>{}, unavailable: <String>{'circle'}));
      expect(done, isTrue);
      expect(sync.value, isNull);
      expect(port.scheduled, isEmpty);
      expect(await service.enabled('circle'), isFalse);
    });
  });

  // -------------------------------------------------------------------------
  group('alarma de prueba y reprogramación', () {
    test('la alarma de prueba exige alarmas nativas y una sesión iniciada',
        () async {
      final plain = ReminderService(
          port: FakeReminderPort(),
          store: MemoryReminders(),
          load: (_) async => []);
      addTearDown(plain.dispose);
      await plain.bind('qa');
      await expectLater(
          plain.testAlarm(),
          throwsA(isA<StateError>().having((e) => e.message, 'mensaje',
              'Los avisos de alarma no están disponibles.')));

      final alarms = ReminderService(
          port: _AlarmPort(), store: MemoryReminders(), load: (_) async => []);
      addTearDown(alarms.dispose);
      await expectLater(alarms.testAlarm(), throwsStateError);
    });

    test('la alarma de prueba falla si la sesión guardada cambió', () async {
      final store = MemoryReminders();
      final service = ReminderService(
          port: _AlarmPort(), store: store, load: (_) async => []);
      addTearDown(service.dispose);
      await service.bind('qa');
      store.value = jsonEncode(
          {'owner': 'otra', 'next': 1000, 'circles': <String, Object?>{}});
      await expectLater(
          service.testAlarm(),
          throwsA(isA<StateError>()
              .having((e) => e.message, 'mensaje', 'La sesión cambió.')));
    });

    test(
        'la alarma de prueba suena en 8 segundos y sobrevive a la limpieza '
        'de huérfanas hasta desactivar', () async {
      final port = _AlarmPort(), store = MemoryReminders();
      ReminderService open() => ReminderService(
          port: port, store: store, now: () => now, load: (_) async => []);
      final first = open();
      addTearDown(first.dispose);
      await first.bind('qa');
      await first.testAlarm();
      expect(port.scheduled[AndroidCareAlarms.testId],
          now.add(const Duration(seconds: 8)));
      expect(jsonDecode(store.value!)['alarmTest'], isTrue);

      final reopened = open();
      addTearDown(reopened.dispose);
      await reopened.bind('qa');
      expect(port.scheduled, contains(AndroidCareAlarms.testId));

      await reopened.disable('circle');
      expect(port.scheduled, isNot(contains(AndroidCareAlarms.testId)));
      expect(jsonDecode(store.value!), isNot(contains('alarmTest')));
    });

    test('una alarma ya vencida sin atender no se vuelve a programar',
        () async {
      final port = _AlarmPort();
      final service = ReminderService(
        port: port,
        store: MemoryReminders(),
        now: () => now,
        load: (_) async => [],
        loadEntries: (_, __) async => (
          entries: [_entry('a', now.add(const Duration(minutes: 10)))],
          medications: false
        ),
      );
      addTearDown(service.dispose);
      await service.bind('qa');
      await service.enable('circle');
      final id = port.scheduled.keys.single;
      final scheduledCalls = port.calls;
      port.phases[id] = 'missed';

      await service.reconcileAll();
      expect(port.calls, scheduledCalls);
      expect(port.scheduled.keys, [id]);
      expect(port.phases[id], 'missed');
    });

    test('con la API anterior un duplicado a la misma hora no suma otra alarma',
        () async {
      final port = _AlarmPort();
      final at = now.add(const Duration(minutes: 20));
      var entries = [_entry('one', at)];
      final service = ReminderService(
        port: port,
        store: MemoryReminders(),
        now: () => now,
        load: (_) async => [],
        loadEntries: (_, __) async => (entries: entries, medications: null),
      );
      addTearDown(service.dispose);
      await service.bind('qa');
      await service.enable('circle');
      expect(port.calls, 1);

      entries = [_entry('one', at), _entry('dup', at)];
      await service.reconcileAll();
      expect(port.calls, 1);
      expect(port.scheduled, hasLength(1));
    });

    test('las referencias de alarmas se limitan a 120 y conservan las perdidas',
        () async {
      final port = _AlarmPort();
      final store = MemoryReminders();
      store.value = jsonEncode({
        'owner': 'qa',
        'next': 1000,
        'circles': {
          'circle': {'ids': <int>[], 'active': true, 'updated': true}
        },
        'alarmTargets': {
          for (var i = 0; i < 130; i++)
            '${5000 + i}': {
              'kind': 'activity',
              'id': 'ref-$i',
              'at': now.add(Duration(minutes: i + 1)).toIso8601String(),
              'patient': 'circle'
            }
        },
      });
      port.phases[5000] = 'missed';
      final service = ReminderService(
        port: port,
        store: store,
        now: () => now,
        load: (_) async => [],
        loadEntries: (_, __) async =>
            (entries: <CareAlarmEntry>[], medications: false),
      );
      addTearDown(service.dispose);
      await service.bind('qa');
      await service.enable('circle');
      final targets = jsonDecode(store.value!)['alarmTargets'] as Map;
      expect(targets, hasLength(120));
      expect(targets, contains('5000'));
      expect(targets, isNot(contains('5001')));
      expect(targets, contains('5011'));
    });

    test('consultar sin sesión no hace nada y activar exige iniciar sesión',
        () async {
      final service = ReminderService(
          port: FakeReminderPort(),
          store: MemoryReminders(),
          load: (_) async => []);
      addTearDown(service.dispose);
      expect(await service.reconcile('circle'), isNull);
      await expectLater(
          service.enable('circle'),
          throwsA(isA<StateError>().having((e) => e.message, 'mensaje',
              'Inicia sesión para activar avisos.')));
    });

    test('reconciliar un círculo no vuelve a consultar los otros ya cargados',
        () async {
      final loads = <String>[];
      final service = ReminderService(
        port: FakeReminderPort(),
        store: MemoryReminders(),
        now: () => now,
        load: (patient) async {
          loads.add(patient);
          return [];
        },
      );
      addTearDown(service.dispose);
      await service.bind('qa');
      await service.enable('one');
      await service.enable('two');
      expect(loads, ['one', 'two', 'one']);
      await service.reconcile('one');
      expect(loads, ['one', 'two', 'one', 'one']);
    });

    test('sin ajustes propios del puerto, abrir ajustes vuelve a pedir permiso',
        () async {
      final port = _AskingPort();
      final service = ReminderService(
          port: port, store: MemoryReminders(), load: (_) async => []);
      addTearDown(service.dispose);
      await service.openNotificationSettings();
      expect(port.asked, 1);
      expect(await service.exactAllowed(), isNull);
      expect(await service.unreviewedChannelEnabled(), isNull);
    });
  });

  // -------------------------------------------------------------------------
  group('consultas de agenda a la API', () {
    Map<String, dynamic> page(
            {String date = '2026-11-05',
            bool record = true,
            bool more = false,
            List<Map<String, dynamic>> items = const []}) =>
        {
          'date': date,
          'can_record_doses': record,
          'has_more': more,
          'items': items
        };

    test('las tomas se leen por páginas, hoy y mañana, en orden', () async {
      final seen = <RequestOptions>[];
      final client = _client((request) {
        final q = request.queryParameters;
        final item = {'status': 'pending', 'can_log': true, 'n': '$q'};
        return q['on'] == null
            ? page(more: q['page'] == 1, items: [item])
            : page(items: [item]);
      }, seen);
      final rows = await upcomingDoses(client, 'p1');
      expect(rows, hasLength(3));
      expect(seen.map((r) => r.path), everyElement('/patients/p1/doses'));
      expect(seen.map((r) => r.queryParameters), [
        {'page': 1},
        {'page': 2},
        {'page': 1, 'on': '2026-11-06'},
      ]);
    });

    test('sin permiso para registrar tomas no devuelve ninguna', () async {
      final client = _client((_) => page(record: false, items: [
            {'status': 'pending', 'can_log': true}
          ]));
      expect(await upcomingDoses(client, 'p1'), isEmpty);
    });

    test('más de diez páginas se rechaza con un mensaje del piloto', () async {
      final client = _client((_) => page(more: true));
      await expectLater(
          upcomingDoses(client, 'p1'),
          throwsA(isA<StateError>()
              .having((e) => e.message, 'mensaje', contains('piloto'))));
    });

    test('los controles se leen como horas en UTC', () async {
      final seen = <RequestOptions>[];
      final client = _client(
          (_) => {
                'times': ['2026-11-06T10:00:00-03:00', '2026-11-07T09:30:00Z']
              },
          seen);
      final times = await upcomingCareTimes(client, 'p1');
      expect(seen.single.path, '/patients/p1/reminders');
      expect(times, [
        DateTime.utc(2026, 11, 6, 13),
        DateTime.utc(2026, 11, 7, 9, 30),
      ]);
      expect(times.every((t) => t.isUtc), isTrue);
    });

    test(
        'el calendario nuevo conserva solo tipos conocidos y respeta el '
        'permiso de medicamentos', () async {
      final seen = <RequestOptions>[];
      Map<String, dynamic> body(bool medications) => {
            'can_receive_medication_reminders': medications,
            'entries': [
              {'kind': 'activity', 'id': 'a1', 'at': '2026-11-06T10:00:00Z'},
              {'kind': 'dose', 'id': 'd1', 'at': '2026-11-06T11:00:00Z'},
              {'kind': 'control', 'id': 'c1', 'at': '2026-11-06T12:00:00Z'},
              {'kind': 'desconocida', 'id': 'x', 'at': '2026-11-06T13:00:00Z'},
            ],
          };
      var medications = true;
      final client = _client((_) => body(medications), seen);
      var feed = (await upcomingCareAlarms(client, 'p1', ['a1', 'd1']))!;
      expect(feed.medications, isTrue);
      expect(feed.entries.map((e) => e.key),
          ['activity:a1', 'dose:d1', 'control:c1']);
      expect(seen.single.queryParameters, {
        'dose_hours': 72,
        'tracked': ['a1', 'd1']
      });

      medications = false;
      feed = (await upcomingCareAlarms(client, 'p1', []))!;
      expect(feed.medications, isFalse);
      expect(feed.entries.map((e) => e.key), ['activity:a1', 'control:c1']);
      expect(seen.last.queryParameters, {'dose_hours': 72});
    });

    test('con la API anterior suma las tomas pendientes de las próximas 24 h',
        () async {
      final soon = DateTime.now().toUtc().add(const Duration(hours: 1));
      final late = DateTime.now().toUtc().add(const Duration(hours: 30));
      final client = _client((request) {
        if (request.path.endsWith('/reminders')) {
          return {
            'times': [soon.add(const Duration(hours: 2)).toIso8601String()]
          };
        }
        return page(items: [
          {
            'status': 'pending',
            'can_log': true,
            'scheduled_at': soon.toIso8601String()
          },
          {
            'status': 'pending',
            'can_log': true,
            'scheduled_at': late.toIso8601String()
          },
          {
            'status': 'taken',
            'can_log': true,
            'scheduled_at': soon.toIso8601String()
          },
          {
            'status': 'pending',
            'can_log': false,
            'scheduled_at': soon.toIso8601String()
          },
        ]);
      });
      final feed = (await upcomingCareAlarms(client, 'p1', []))!;
      expect(feed.medications, isNull);
      expect(feed.entries, hasLength(3));
      expect(
          feed.entries.map((e) => e.kind), everyElement(CareAlarmKind.legacy));
      expect(
          feed.entries.map((e) => e.key), ['legacy:0', 'legacy:1', 'legacy:2']);
    });

    test('con la API anterior un 403 en tomas conserva solo los controles',
        () async {
      final client = _client((request) => request.path.endsWith('/reminders')
          ? {
              'times': ['2026-11-06T10:00:00Z']
            }
          : 403);
      final feed = (await upcomingCareAlarms(client, 'p1', []))!;
      expect(feed.entries.map((e) => e.key), ['legacy:0']);
    });

    test(
        'con la API anterior un error de servidor o una toma inválida se '
        'propaga', () async {
      final failing = _client((request) =>
          request.path.endsWith('/reminders') ? {'times': <String>[]} : 500);
      await expectLater(
          upcomingCareAlarms(failing, 'p1', []), throwsA(isA<DioException>()));

      final malformed = _client((request) => request.path.endsWith('/reminders')
          ? {'times': <String>[]}
          : page(items: [
              {'status': 7, 'can_log': true}
            ]));
      await expectLater(
          upcomingCareAlarms(malformed, 'p1', []), throwsFormatException);
    });
  });

  // -------------------------------------------------------------------------
  group('NativeReminderPort en Android', () {
    NativeReminderPort open() => NativeReminderPort(LocalNotices());
    DateTime later() => DateTime.now().toUtc().add(const Duration(hours: 2));

    test('el permiso pide notificaciones y confirma que el canal siga activo',
        () async {
      final native = _asAndroid();
      var channels = <Map<String, Object?>>[
        _channel('agecare_review_v2', Importance.high)
      ];
      native.replies['local:getNotificationChannels'] = (_) => channels;
      final port = open();
      expect(port.supported, isTrue);
      expect(port.supportsAlarm, isTrue);
      expect(await port.permission(), isTrue);

      channels = [_channel('agecare_review_v2', Importance.none)];
      expect(await port.permission(), isFalse);

      channels = [];
      native.replies['local:requestNotificationsPermission'] = (_) => false;
      expect(await port.permission(), isFalse);
    });

    test('allowed falla si Android niega las alarmas o no lista los canales',
        () async {
      final native = _asAndroid();
      final port = open();
      native.replies['alarm:permitted'] = (_) => false;
      expect(await port.allowed(), isFalse);

      native.replies['alarm:permitted'] = (_) => true;
      native.replies['local:getNotificationChannels'] = (_) => null;
      await expectLater(
          port.allowed(),
          throwsA(isA<StateError>().having((e) => e.message, 'mensaje',
              'No pudimos comprobar los canales.')));
    });

    test('al iniciar retira el canal anterior una sola vez', () async {
      final native = _asAndroid();
      final port = open();
      await port.init();
      await port.init();
      expect(native.count('local:deleteNotificationChannel'), 1);
      expect(native.args['local:deleteNotificationChannel']!.single,
          'agecare_review');
    });

    test('con avisos nuevos pendientes no retira el canal anterior', () async {
      final native = _asAndroid();
      native.replies['local:pendingNotificationRequests'] = (_) => [
            {'id': 1001, 'title': null, 'body': null, 'payload': null}
          ];
      await open().init();
      expect(native.count('local:deleteNotificationChannel'), 0);
    });

    test('programar usa alarma exacta y cae a la inexacta si no hay permiso',
        () async {
      final native = _asAndroid();
      String mode(Map call) =>
          (call['platformSpecifics'] as Map)['scheduleMode'] as String;
      final port = open();
      await port.schedule(1001, later());
      expect(native.argsOf('local:zonedSchedule').map(mode),
          ['exactAllowWhileIdle']);
      expect(native.argsOf('local:zonedSchedule').single['id'], 1001);

      var first = true;
      native.replies['local:zonedSchedule'] = (_) {
        if (first) {
          first = false;
          throw PlatformException(code: 'exact_alarms_not_permitted');
        }
        return null;
      };
      await port.schedule(1002, later());
      expect(native.argsOf('local:zonedSchedule').map(mode).skip(1),
          ['exactAllowWhileIdle', 'inexactAllowWhileIdle']);

      native.replies['local:canScheduleExactNotifications'] = (_) => false;
      native.replies['local:zonedSchedule'] = (_) => null;
      await port.schedule(1003, later());
      expect(mode(native.argsOf('local:zonedSchedule').last),
          'inexactAllowWhileIdle');
    });

    test('un error distinto de permiso de alarma exacta no se disimula',
        () async {
      final native = _asAndroid();
      native.replies['local:zonedSchedule'] =
          (_) => throw PlatformException(code: 'fallo_interno');
      await expectLater(
          open().schedule(1001, later()),
          throwsA(isA<PlatformException>()
              .having((e) => e.code, 'código', 'fallo_interno')));
      expect(native.count('local:zonedSchedule'), 1);
    });

    test('cancelar retira la alarma nativa y el aviso local', () async {
      final native = _asAndroid();
      await open().cancel(1234);
      expect(native.argsOf('alarm:cancel').single['id'], 1234);
      expect(native.argsOf('local:cancel').single['id'], 1234);
    });

    test('cancelAll limpia alarmas, avisos propios pendientes y activos',
        () async {
      final native = _asAndroid();
      native.replies['local:pendingNotificationRequests'] = (_) => [
            {'id': 999},
            {'id': 1000},
            {'id': 1005},
          ];
      native.replies['local:getActiveNotifications'] = (_) => [
            {'id': 7, 'channelId': 'agecare_review_v2'},
            {'id': 8, 'channelId': 'agecare_review'},
            {'id': 9, 'channelId': 'canal_ajeno', 'tag': 'x'},
          ];
      await open().cancelAll();
      expect(native.count('alarm:clear'), 1);
      expect(native.argsOf('local:cancel').map((a) => a['id']),
          [1000, 1005, 7, 8]);
    });

    test('pendingIds une alarmas nativas y avisos locales desde 1000',
        () async {
      final native = _asAndroid();
      native.replies['alarm:pending'] = (_) => [1001, 1002];
      native.replies['local:pendingNotificationRequests'] = (_) => [
            {'id': 5},
            {'id': 1002},
            {'id': 1003},
          ];
      expect(await open().pendingIds(), {1001, 1002, 1003});
    });

    test('la precisión exacta se consulta, se solicita y rearma las alarmas',
        () async {
      final native = _asAndroid();
      final port = open();
      expect(await port.exactAllowed(), isTrue);
      native.replies['local:canScheduleExactNotifications'] = (_) => null;
      expect(await port.exactAllowed(), isFalse);
      native.replies['local:requestExactAlarmsPermission'] = (_) => false;
      expect(await port.requestExact(), isFalse);
      expect(native.count('alarm:rearm'), 1);
    });

    test(
        'la prueba local muestra un aviso sin datos de salud y cuenta los '
        'activos', () async {
      final native = _asAndroid();
      native.replies['local:getActiveNotifications'] = (_) => [
            {'id': 1},
            {'id': 2},
            {'id': 3}
          ];
      final port = open();
      await port.probe();
      final shown = native.argsOf('local:show').single;
      expect(shown['id'], 1);
      expect(shown['title'], contains('prueba'));
      expect(shown['body'], contains('sin datos de salud'));
      expect(await port.activeCount(), 3);
    });

    test('abrir los ajustes falla con mensaje si Android no los abre',
        () async {
      final native = _asAndroid();
      final port = open();
      await port.openNotificationSettings();
      native.replies['local:openAppNotificationSettings'] = (_) => false;
      await expectLater(
          port.openNotificationSettings(),
          throwsA(isA<StateError>().having((e) => e.message, 'mensaje',
              'No pudimos abrir los ajustes de avisos.')));
    });

    test('las alarmas nativas delegan fases, rearmado y programación',
        () async {
      final native = _asAndroid();
      native.replies['alarm:phases'] =
          (_) => {'1001': 'scheduled', '1002': 'missed'};
      final port = open();
      expect(await port.alarmPhases(), {1001: 'scheduled', 1002: 'missed'});
      await port.rearmAlarms();
      expect(native.count('alarm:rearm'), 1);
      final at = DateTime.utc(2026, 12, 1, 8);
      await port.scheduleAlarm(1001, at, test: true);
      expect(native.argsOf('alarm:schedule').single,
          {'id': 1001, 'time': at.millisecondsSinceEpoch, 'test': true});
      expect(await port.unreviewedChannelEnabled(), isTrue);
    });
  });

  // -------------------------------------------------------------------------
  group('NativeReminderPort en iOS y otras plataformas', () {
    test('en iOS el permiso se pide y se consulta sin alarmas nativas',
        () async {
      final native = _asIos();
      final port = NativeReminderPort(LocalNotices());
      expect(port.supportsAlarm, isFalse);
      expect(await port.permission(), isTrue);
      final request = native.argsOf('local:requestPermissions').single;
      expect(request['alert'], isTrue);
      expect(request['sound'], isTrue);
      expect(request['badge'], isFalse);
      expect(await port.allowed(), isTrue);

      native.replies['local:requestPermissions'] = (_) => null;
      expect(await port.permission(), isFalse);
      native.replies['local:checkPermissions'] = (_) => null;
      expect(await port.allowed(), isFalse);

      expect(await port.alarmPhases(), isEmpty);
      await port.rearmAlarms();
      expect(await port.exactAllowed(), isNull);
      expect(await port.requestExact(), isNull);
      expect(native.calls.where((c) => c.startsWith('alarm:')), isEmpty);
    });

    test('en iOS cancelAll solo retira avisos propios y no usa alarmas',
        () async {
      final native = _asIos();
      native.replies['local:getActiveNotifications'] = (_) => [
            {'id': 1},
            {'id': 1500},
            {'id': 50}
          ];
      native.replies['local:pendingNotificationRequests'] = (_) => [
            {'id': 5},
            {'id': 1200}
          ];
      final port = NativeReminderPort(LocalNotices());
      await port.cancelAll();
      // En iOS el identificador viaja solo, sin mapa.
      expect(native.args['local:cancel'], [1200, 1, 1500]);
      expect(await port.pendingIds(), {1200});
      await port.cancel(1500);
      expect(native.calls.where((c) => c.startsWith('alarm:')), isEmpty);
    });

    test('en iOS programar usa el aviso local normal', () async {
      final native = _asIos();
      await NativeReminderPort(LocalNotices())
          .schedule(1001, DateTime.now().toUtc().add(const Duration(hours: 2)));
      expect(native.count('local:zonedSchedule'), 1);
      expect(native.argsOf('local:zonedSchedule').single['id'], 1001);
    });

    test('en una plataforma sin avisos todo queda inerte', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final native = _installNative();
      final port = NativeReminderPort(LocalNotices());
      expect(port.supported, isFalse);
      expect(await port.permission(), isFalse);
      expect(await port.allowed(), isFalse);
      await port.schedule(
          1001, DateTime.now().toUtc().add(const Duration(hours: 2)));
      await port.cancel(1001);
      await port.cancelAll();
      await port.probe();
      expect(await port.pendingIds(), isEmpty);
      expect(await port.activeCount(), 0);
      expect(await port.exactAllowed(), isNull);
      expect(native.calls, isEmpty);
    });
  });

  // -------------------------------------------------------------------------
  group('reminderServiceProvider', () {
    Object? agenda(RequestOptions request, DateTime at) {
      if (request.path == '/patients/circle/reminders') {
        return {
          'can_receive_medication_reminders': false,
          'entries': [
            {'kind': 'activity', 'id': 'act-1', 'at': at.toIso8601String()}
          ],
        };
      }
      return null;
    }

    test('en Android programa la alarma nativa y guarda la credencial emitida',
        () async {
      final native = _asAndroid();
      native.replies['local:getNotificationChannels'] = (_) => <Object?>[];
      final at = DateTime.now().toUtc().add(const Duration(minutes: 40));
      final seen = <RequestOptions>[];
      final client = _client((request) {
        if (request.path == '/reminder-sync/credential') {
          return {
            'token': _token,
            'expires_at': DateTime.now()
                .toUtc()
                .add(const Duration(days: 3))
                .toIso8601String()
          };
        }
        return agenda(request, at);
      }, seen);
      final container = ProviderContainer(overrides: [
        apiClientProvider.overrideWithValue(client),
        localNoticesProvider.overrideWithValue(LocalNotices()),
      ]);
      addTearDown(container.dispose);
      final service = container.read(reminderServiceProvider);
      await service.bind('qa');
      final result = await service.enable('circle');
      await pumpEventQueue(times: 60);

      expect(result.permitted, isTrue);
      expect(result.scheduled, 1);
      expect(native.count('alarm:tryLock'), greaterThan(0));
      final alarm = native.argsOf('alarm:schedule').single;
      expect(alarm['id'], greaterThanOrEqualTo(1000));
      expect(alarm['time'], at.millisecondsSinceEpoch);
      expect(alarm['test'], isFalse);
      final reminders =
          seen.firstWhere((r) => r.path == '/patients/circle/reminders');
      expect(reminders.queryParameters['dose_hours'], 72);
      expect(seen.map((r) => r.path), contains('/reminder-sync/credential'));
      expect(
          seen.firstWhere((r) => r.path == '/reminder-sync/credential').method,
          'POST');
      final lease = await SecureReminderSyncStore().read();
      expect(lease?.owner, 'qa');
      expect(lease?.token, _token);
    });

    test('si el servidor no ofrece sincronización (404) no guarda credencial',
        () async {
      _asAndroid();
      final at = DateTime.now().toUtc().add(const Duration(minutes: 40));
      final seen = <RequestOptions>[];
      final client = _client(
          (request) => request.path == '/reminder-sync/credential'
              ? 404
              : agenda(request, at),
          seen);
      final container = ProviderContainer(overrides: [
        apiClientProvider.overrideWithValue(client),
        localNoticesProvider.overrideWithValue(LocalNotices()),
      ]);
      addTearDown(container.dispose);
      final service = container.read(reminderServiceProvider);
      await service.bind('qa');
      await service.enable('circle');
      await pumpEventQueue(times: 60);
      expect(seen.map((r) => r.path), contains('/reminder-sync/credential'));
      expect(await SecureReminderSyncStore().read(), isNull);
    });

    test(
        'si la agenda nueva no existe (404) cae a tomas y controles por separado',
        () async {
      final native = _asIos();
      final soon = DateTime.now().toUtc().add(const Duration(hours: 1));
      var reminderCalls = 0;
      final seen = <RequestOptions>[];
      final client = _client((request) {
        if (request.path == '/patients/circle/doses') {
          return {
            'date': '2026-11-05',
            'can_record_doses': true,
            'has_more': false,
            // Solo hoy trae la toma; mañana (parámetro "on") no trae ninguna.
            'items': [
              if (request.queryParameters['on'] == null)
                {
                  'status': 'pending',
                  'can_log': true,
                  'scheduled_at': soon.toIso8601String()
                }
            ],
          };
        }
        // Primero la agenda nueva (no existe); luego solo los controles.
        return ++reminderCalls == 1
            ? 404
            : {
                'times': [soon.add(const Duration(hours: 3)).toIso8601String()]
              };
      }, seen);
      final container = ProviderContainer(overrides: [
        apiClientProvider.overrideWithValue(client),
        localNoticesProvider.overrideWithValue(LocalNotices()),
      ]);
      addTearDown(container.dispose);
      final service = container.read(reminderServiceProvider);
      await service.bind('qa');
      final result = await service.enable('circle');
      expect(result.scheduled, 2);
      expect(result.available, 2);
      expect(native.count('local:zonedSchedule'), 2);
      expect(seen.where((r) => r.path == '/patients/circle/reminders'),
          hasLength(2));
      expect(seen.where((r) => r.path == '/patients/circle/doses'), isNotEmpty);
    });

    test('en iOS usa avisos locales y no pide credencial de segundo plano',
        () async {
      final native = _asIos();
      final at = DateTime.now().toUtc().add(const Duration(minutes: 40));
      final seen = <RequestOptions>[];
      final client = _client((request) => agenda(request, at), seen);
      final container = ProviderContainer(overrides: [
        apiClientProvider.overrideWithValue(client),
        localNoticesProvider.overrideWithValue(LocalNotices()),
      ]);
      addTearDown(container.dispose);
      final service = container.read(reminderServiceProvider);
      await service.bind('qa');
      final result = await service.enable('circle');
      await pumpEventQueue(times: 60);
      expect(result.scheduled, 1);
      expect(native.count('local:zonedSchedule'), 1);
      expect(native.calls.where((c) => c.startsWith('alarm:')), isEmpty);
      expect(seen.map((r) => r.path),
          isNot(contains('/reminder-sync/credential')));
    });
  });
}
