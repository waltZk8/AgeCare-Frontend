import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import '../config/app_config.dart';
import 'care_alarm.dart';
import 'local_notices.dart';
import 'reminder_service.dart';
import 'reminder_sync_client.dart';

const _calendarTask = 'agecare-reminder-calendar-v1';
const _periodicWork = 'agecare-reminder-periodic-v1';
const _hintWork = 'agecare-reminder-hint-v1';
final _connected = Constraints(networkType: NetworkType.connected);
Future<void>? _initializing;

Future<void> initializeReminderWork() async {
  if (!AndroidCareAlarms.supported) return;
  try {
    await (_initializing ??= Workmanager().initialize(reminderWorkDispatcher));
  } catch (_) {
    _initializing = null;
    rethrow;
  }
}

Future<void> setReminderWork(bool enabled) async {
  if (!AndroidCareAlarms.supported) return;
  await initializeReminderWork();
  final work = Workmanager();
  if (!enabled) {
    await work.cancelByUniqueName(_periodicWork);
    await AndroidCareAlarms().withReminderLock(
        () => work.cancelByUniqueName(_hintWork),
        hintQueue: true);
    return;
  }
  await work.registerPeriodicTask(_periodicWork, _calendarTask,
      frequency: const Duration(hours: 1),
      constraints: _connected,
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep);
}

Future<void> enqueueReminderHint() async {
  if (!AndroidCareAlarms.supported) return;
  try {
    await AndroidCareAlarms().withReminderLock(() async {
      if (await SecureReminderSyncStore().read() == null) return;
      await initializeReminderWork();
      await enqueueReminderSuccessor(
        hasWaitingWork: () async => (await AndroidCareAlarms.channel
            .invokeMethod<bool>('hasWaitingReminderWork', _hintWork))!,
        append: () => Workmanager().registerOneOffTask(_hintWork, _calendarTask,
            constraints: _connected,
            existingWorkPolicy: ExistingWorkPolicy.append,
            initialDelay: const Duration(seconds: 6)),
      );
    }, hintQueue: true);
  } catch (_) {
    // Periodic work and the foreground refresh are independent of the hint.
  }
}

@visibleForTesting
Future<void> enqueueReminderSuccessor({
  required Future<bool> Function() hasWaitingWork,
  required Future<void> Function() append,
}) async {
  const budget = Duration(seconds: 5);
  if (await hasWaitingWork().timeout(budget)) return;
  await append().timeout(budget);

  // The Flutter plugin acknowledges the enqueue call before Android commits it.
  // The caller keeps the queue lock until a future run is visible in Android.
  final elapsed = Stopwatch()..start();
  while (!await hasWaitingWork().timeout(budget)) {
    if (elapsed.elapsed >= budget) {
      throw TimeoutException('Android no confirmó la tarea de agenda.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

@pragma('vm:entry-point')
void reminderWorkDispatcher() {
  WidgetsFlutterBinding.ensureInitialized();
  Workmanager().executeTask((task, _) async {
    if (task != _calendarTask) return true;
    final local = LocalNotices();
    final service = ReminderService(
      port: NativeReminderPort(local),
      store: SecureReminderStore(),
      syncStore: SecureReminderSyncStore(),
      lock: AndroidCareAlarms().withReminderLock,
      load: (_) async =>
          throw UnsupportedError('El trabajo solo lee la agenda.'),
    );
    try {
      return await service.syncInBackground((token, tracked) =>
          readReminderCalendar(AppConfig.apiBaseUrl, token, tracked));
    } catch (_) {
      return false;
    } finally {
      service.dispose();
      local.dispose();
    }
  });
}
