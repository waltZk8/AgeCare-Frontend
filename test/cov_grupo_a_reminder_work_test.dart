import 'dart:async';
import 'dart:convert';

import 'package:agecare_app/core/reminders/care_alarm.dart';
import 'package:agecare_app/core/reminders/reminder_sync_client.dart';
import 'package:agecare_app/core/reminders/reminder_work.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workmanager/workmanager.dart';

const _calendarTask = 'agecare-reminder-calendar-v1';
const _periodicWork = 'agecare-reminder-periodic-v1';
const _hintWork = 'agecare-reminder-hint-v1';
const _executeChannel =
    'dev.flutter.pigeon.workmanager_platform_interface.WorkmanagerFlutterApi.executeTask';

/// Plataforma de Workmanager que solo anota lo que la app le pide.
class _FakeWorkmanager extends WorkmanagerPlatform {
  final calls = <String>[];
  Object? initializeError;
  int initializes = 0;
  Map<String, Object?>? periodic;
  Map<String, Object?>? oneOff;

  @override
  Future<void> initialize(Function callbackDispatcher,
      {bool isInDebugMode = false}) async {
    initializes++;
    calls.add('initialize');
    final error = initializeError;
    if (error != null) throw error;
  }

  @override
  Future<void> registerPeriodicTask(String uniqueName, String taskName,
      {Duration? frequency,
      Duration? flexInterval,
      Map<String, dynamic>? inputData,
      Duration? initialDelay,
      Constraints? constraints,
      ExistingPeriodicWorkPolicy? existingWorkPolicy,
      BackoffPolicy? backoffPolicy,
      Duration? backoffPolicyDelay,
      String? tag,
      ForegroundServiceConfig? foregroundServiceConfig}) async {
    calls.add('periodic:$uniqueName');
    periodic = {
      'unique': uniqueName,
      'task': taskName,
      'frequency': frequency,
      'network': constraints?.networkType,
      'policy': existingWorkPolicy,
    };
  }

  @override
  Future<void> registerOneOffTask(String uniqueName, String taskName,
      {Map<String, dynamic>? inputData,
      Duration? initialDelay,
      Constraints? constraints,
      ExistingWorkPolicy? existingWorkPolicy,
      BackoffPolicy? backoffPolicy,
      Duration? backoffPolicyDelay,
      String? tag,
      OutOfQuotaPolicy? outOfQuotaPolicy,
      ForegroundServiceConfig? foregroundServiceConfig,
      bool expedited = false}) async {
    calls.add('oneoff:$uniqueName');
    oneOff = {
      'unique': uniqueName,
      'task': taskName,
      'delay': initialDelay,
      'network': constraints?.networkType,
      'policy': existingWorkPolicy,
    };
  }

  @override
  Future<void> cancelByUniqueName(String uniqueName) async {
    calls.add('cancel:$uniqueName');
  }
}

final _fake = _FakeWorkmanager();

/// Canal nativo: registra llamadas y permite fijar si ya hay trabajo en cola.
final _native = <String>[];
final _waitingAnswers = <bool>[];
Object? _channelFailure;

Future<Object?> _nativeHandler(MethodCall call) async {
  final failure = _channelFailure;
  if (failure != null) throw failure;
  switch (call.method) {
    case 'tryLock':
      _native.add('tryLock:${call.arguments}');
      return true;
    case 'unlock':
      _native.add('unlock:${call.arguments}');
      return null;
    case 'hasWaitingReminderWork':
      _native.add('waiting:${call.arguments}');
      return _waitingAnswers.isEmpty ? false : _waitingAnswers.removeAt(0);
  }
  return null;
}

Future<void> _storeLease() => SecureReminderSyncStore().write((
      owner: 'dueño',
      token: 'ars1_${'b' * 43}',
      expires: DateTime.utc(2027, 1, 1),
    ));

Future<bool?> _runTask(String task) async {
  final completer = Completer<bool?>();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
          _executeChannel,
          const StandardMessageCodec().encodeMessage([task, null]),
          (data) {
    final reply = const StandardMessageCodec().decodeMessage(data) as List;
    completer.complete(reply.first as bool?);
  });
  return completer.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUpAll(() {
    // El paquete elige su implementación al crear el singleton: en Linux
    // (CI) instala la suya si ve otra. Se crea primero y luego se sustituye.
    Workmanager();
    WorkmanagerPlatform.instance = _fake;
  });

  setUp(() {
    _fake.calls.clear();
    _fake.periodic = _fake.oneOff = null;
    _native.clear();
    _waitingAnswers.clear();
    _channelFailure = null;
    FlutterSecureStorage.setMockInitialValues({});
    messenger.setMockMethodCallHandler(
        AndroidCareAlarms.channel, _nativeHandler);
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(AndroidCareAlarms.channel, null);
  });

  group('fuera de Android', () {
    test('ninguna operación toca Workmanager ni el canal nativo', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await initializeReminderWork();
      await setReminderWork(true);
      await setReminderWork(false);
      await enqueueReminderHint();
      expect(_fake.calls, isEmpty);
      expect(_native, isEmpty);
    });
  });

  group('en Android', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);

    test(
        'si la inicialización falla se informa y el siguiente intento vuelve a '
        'inicializar; una vez lista no se repite', () async {
      _fake.initializeError = StateError('sin plugin');
      await expectLater(initializeReminderWork(), throwsStateError);
      expect(_fake.initializes, 1);

      _fake.initializeError = null;
      await initializeReminderWork();
      expect(_fake.initializes, 2);

      await initializeReminderWork();
      await setReminderWork(true);
      expect(_fake.initializes, 2);
    });

    test('activar registra una tarea periódica horaria que exige conexión',
        () async {
      await setReminderWork(true);
      expect(_fake.calls, ['periodic:$_periodicWork']);
      expect(_fake.periodic!['task'], _calendarTask);
      expect(_fake.periodic!['frequency'], const Duration(hours: 1));
      expect(_fake.periodic!['network'], NetworkType.connected);
      expect(_fake.periodic!['policy'], ExistingPeriodicWorkPolicy.keep);
      expect(_native, isEmpty);
    });

    test(
        'desactivar cancela la periódica y, bajo el candado de la cola de '
        'avisos, la tarea de aviso', () async {
      await setReminderWork(false);
      expect(_fake.calls, ['cancel:$_periodicWork', 'cancel:$_hintWork']);
      expect(_native, ['tryLock:true', 'unlock:true']);
    });

    test('sin credencial de agenda no se encola ningún aviso', () async {
      await enqueueReminderHint();
      expect(_fake.oneOff, isNull);
      expect(_native, ['tryLock:true', 'unlock:true']);
    });

    test(
        'con credencial encola una tarea única con retraso y espera a que '
        'Android la confirme', () async {
      await _storeLease();
      _waitingAnswers.addAll([false, false, true]);
      await enqueueReminderHint();
      expect(_fake.calls, ['oneoff:$_hintWork']);
      expect(_fake.oneOff!['task'], _calendarTask);
      expect(_fake.oneOff!['delay'], const Duration(seconds: 6));
      expect(_fake.oneOff!['network'], NetworkType.connected);
      expect(_fake.oneOff!['policy'], ExistingWorkPolicy.append);
      expect(_native.where((e) => e.startsWith('waiting:')),
          everyElement('waiting:$_hintWork'));
      expect(_native.first, 'tryLock:true');
      expect(_native.last, 'unlock:true');
    });

    test('si ya hay una tarea esperando no se encola otra', () async {
      await _storeLease();
      _waitingAnswers.add(true);
      await enqueueReminderHint();
      expect(_fake.oneOff, isNull);
    });

    test('un fallo del canal nativo no se propaga a quien pide el aviso',
        () async {
      await _storeLease();
      _channelFailure = PlatformException(code: 'fallo');
      await enqueueReminderHint();
      expect(_fake.oneOff, isNull);
    });
  });

  group('enqueueReminderSuccessor', () {
    test('no agrega nada cuando ya existe una sucesora', () async {
      var appended = 0;
      await enqueueReminderSuccessor(
          hasWaitingWork: () async => true,
          append: () async => appended++);
      expect(appended, 0);
    });

    test('falla si Android nunca confirma la tarea agregada', () async {
      var appended = 0;
      await expectLater(
          enqueueReminderSuccessor(
              hasWaitingWork: () async => false,
              append: () async => appended++),
          throwsA(isA<TimeoutException>().having(
              (e) => e.message, 'mensaje', contains('no confirmó'))));
      expect(appended, 1);
    }, timeout: const Timeout(Duration(seconds: 30)));
  });

  group('reminderWorkDispatcher', () {
    // Workmanager solo admite registrar el despachador una vez por isolate.
    setUpAll(reminderWorkDispatcher);
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);

    test('ignora tareas que no son de agenda y las da por completadas',
        () async {
      expect(await _runTask('otra-tarea'), isTrue);
    });

    test('la tarea de agenda sin círculos ni credencial termina bien',
        () async {
      expect(await _runTask(_calendarTask), isTrue);
    });

    test('si la lectura local falla pide reintentar la tarea', () async {
      FlutterSecureStorage.setMockInitialValues({
        'agecare_review_reminders_v1': 'esto no es json',
      });
      expect(await _runTask(_calendarTask), isFalse);
    });

    test('con estado válido pero credencial vencida no consulta al servidor',
        () async {
      FlutterSecureStorage.setMockInitialValues({
        'agecare_review_reminders_v1': jsonEncode({
          'owner': 'dueño',
          'next': 1000,
          'circles': {
            'c1': {'ids': <int>[], 'alarms': <String, dynamic>{}}
          },
        }),
        'reminder_sync_credential_v1': jsonEncode({
          'owner': 'dueño',
          'token': 'ars1_${'c' * 43}',
          'expires_at': '2020-01-01T00:00:00Z',
        }),
      });
      expect(await _runTask(_calendarTask), isTrue);
    });
  });
}
