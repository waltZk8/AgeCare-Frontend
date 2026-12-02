import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agecare_app/core/config/app_config.dart';
import 'package:agecare_app/core/reminders/care_alarm.dart';
import 'package:agecare_app/core/reminders/local_notices.dart';
import 'package:agecare_app/core/reminders/reminder_service.dart';
import 'package:agecare_app/core/reminders/reminder_sync_client.dart';
import 'package:agecare_app/core/reminders/reminder_work.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'WorkManager aplica otro cambio recibido durante la primera consulta',
      (_) async {
    const origin = 'http://localhost:18742';
    expect(const bool.fromEnvironment('MOBILE_QA'), true);
    expect(AppConfig.apiBaseUrl, origin);
    expect(AndroidCareAlarms.supported, true);
    final local = LocalNotices();
    final alarms = NativeReminderPort(local);
    final secure = SecureReminderSyncStore();
    final service = ReminderService(
      port: alarms,
      store: SecureReminderStore(),
      syncStore: secure,
      lock: AndroidCareAlarms().withReminderLock,
      load: (_) async => [],
    );
    addTearDown(() async {
      await setReminderWork(false);
      await service.bind(null);
      service.dispose();
      local.dispose();
    });
    expect(await alarms.allowed(), true,
        reason: 'Habilita los avisos de AgeCare QA.');
    const circle = '00000000-0000-4000-8000-000000000001';
    const activity = '00000000-0000-4000-8000-000000000002';
    const updatedActivity = '00000000-0000-4000-8000-000000000003';
    const token = 'ars1_abcdefghijklmnopqrstuvwxyzABCDEFGHIJ0123456';
    const owner = 'agecare-qa-b2';
    await setReminderWork(false);
    await service.bind(null);
    await service.bind(owner);
    await service.enable(circle, askPermission: false);
    expect(await alarms.pendingIds(), isEmpty);
    await secure.write((
      owner: owner,
      token: token,
      expires: DateTime.now().add(const Duration(hours: 1))
    ));

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 18742);
    addTearDown(() => server.close(force: true));
    final received = Completer<void>();
    final allowResponse = Completer<void>();
    final responseSent = Completer<void>();
    final followUp = Completer<void>();
    var requests = 0;
    server.listen((request) async {
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      if (request.method != 'POST' ||
          request.uri.path != '/api/v1/reminder-sync/calendar' ||
          request.headers.value(HttpHeaders.authorizationHeader) !=
              'Bearer $token' ||
          (body['circles'] as List).single['id'] != circle) {
        request.response.statusCode = 400;
      } else {
        final requestNumber = ++requests;
        if (requestNumber == 1) {
          received.complete();
          await allowResponse.future;
        } else if (!followUp.isCompleted) {
          followUp.complete();
        }
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({
          'circles': {
            circle: {
              'medications': true,
              'entries': [
                {
                  'id': requestNumber == 1 ? activity : updatedActivity,
                  'kind': 'activity',
                  'at': DateTime.now()
                      .toUtc()
                      .add(const Duration(minutes: 30))
                      .toIso8601String()
                }
              ],
            }
          },
          'unavailable': []
        }));
      }
      await request.response.close();
      if (request.response.statusCode == 200 && !responseSent.isCompleted) {
        responseSent.complete();
      }
    });

    // Use the same path as FCM. KEEP used to discard every hint below.
    await enqueueReminderHint();
    await received.future.timeout(const Duration(seconds: 35));
    await AndroidCareAlarms().withReminderLock(() async {
      for (var i = 0; i < 4; i++) {
        await enqueueReminderHint();
      }
      allowResponse.complete();
      await responseSent.future.timeout(const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(await alarms.pendingIds(), isEmpty);
    });
    final deadline = DateTime.now().add(const Duration(seconds: 25));
    Set<int> scheduled;
    do {
      scheduled = await alarms.pendingIds();
      if (scheduled.isNotEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    } while (DateTime.now().isBefore(deadline));
    expect(scheduled, hasLength(1));
    expect((await service.target(scheduled.single, owner))?.entry.reference,
        activity);
    expect((await service.status(circle)).lastUpdated, isNotNull);

    await followUp.future.timeout(const Duration(seconds: 35));
    final updatedDeadline = DateTime.now().add(const Duration(seconds: 25));
    String? reference;
    do {
      final ids = await alarms.pendingIds();
      if (ids.length == 1) {
        reference = (await service.target(ids.single, owner))?.entry.reference;
        if (reference == updatedActivity) break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    } while (DateTime.now().isBefore(updatedDeadline));
    expect(reference, updatedActivity);
    expect(
        await AndroidCareAlarms.channel.invokeMethod<bool>(
            'hasWaitingReminderWork', 'agecare-reminder-hint-v1'),
        isFalse);
    expect(requests, 2);
  });
}
