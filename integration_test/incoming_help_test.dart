import 'package:agecare_app/core/reminders/care_alarm.dart';
import 'package:agecare_app/core/reminders/incoming_help.dart';
import 'package:agecare_app/core/utils/request_id.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/help_notices.dart';

Future<void> waitUntil(Future<bool> Function() check) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (!await check()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Android no confirmó el cambio de audio.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 150));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('ayuda tiene prioridad, se silencia, vence y descarta duplicados',
      (_) async {
    expect(await AndroidIncomingHelp.permitted(), isTrue,
        reason:
            'Habilita el canal de ayuda y el permiso de notificaciones de AgeCare QA.');
    final agenda = AndroidCareAlarms();
    final channel = AndroidCareAlarms.channel;
    Future<bool> playing(String method) async =>
        await channel.invokeMethod<bool>(method) ?? false;
    const activity = 1999892;
    addTearDown(() async {
      await AndroidIncomingHelp.clear();
      await agenda.cancel(activity);
    });
    await agenda.schedule(
        activity, DateTime.now().add(const Duration(seconds: 2)));
    await waitUntil(() => playing('qaPlaying'));
    final help = newRequestId();
    final expiration = DateTime.now().add(const Duration(seconds: 12));
    expect(
        await AndroidIncomingHelp.offer(help, expiration, test: true), isTrue);
    await waitUntil(() => playing('qaHelpPlaying'));
    expect(await playing('qaPlaying'), isFalse);
    final notices = helpNotices(
        (await channel.invokeListMethod<dynamic>('qaHelpNotices'))!);
    expect(notices, hasLength(1));
    expect(notices.single['title'], 'Prueba de ayuda');
    expect(notices.single['actions'], contains('Silenciar'));
    expect(notices.single['group'], 'agecare_help_active_v1');
    final activityNotice =
        await channel.invokeMapMethod<String, dynamic>('qaNotice');
    expect(activityNotice!['group'], 'agecare_care_active_v1');
    expect(activityNotice['actions'], contains('Detener'));
    await agenda.cancel(activity);
    expect(await playing('qaHelpPlaying'), isTrue);
    await agenda.schedule(
        activity, DateTime.now().add(const Duration(seconds: 1)));
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(await playing('qaHelpPlaying'), isTrue);
    expect(await playing('qaPlaying'), isFalse);
    await channel.invokeMethod<void>('qaHelpSilence');
    await waitUntil(() async =>
        !await playing('qaHelpPlaying') && await playing('qaPlaying'));
    expect(
        await AndroidIncomingHelp.offer(help, expiration, test: true), isFalse);
    expect(
        await AndroidIncomingHelp.offer(
            newRequestId(), DateTime.now().subtract(const Duration(seconds: 2)),
            test: true),
        isFalse);
    expect(
        await AndroidIncomingHelp.offer(
            newRequestId(), DateTime.now().add(const Duration(seconds: 5)),
            test: false),
        isTrue);
    await waitUntil(() => playing('qaHelpPlaying'));
    final active = helpNotices(
        (await channel.invokeListMethod<dynamic>('qaHelpNotices'))!);
    final control = active.singleWhere(
        (notice) => notice['channel'] == 'agecare_incoming_help_v1');
    expect(control['text'], 'Pidieron ayuda en tu círculo.');
    expect(control['actions'], containsAll(['Silenciar', 'Voy a atender']));
    await waitUntil(() async =>
        !await playing('qaHelpPlaying') && await playing('qaPlaying'));
    final missed = helpNotices(
        (await channel.invokeListMethod<dynamic>('qaHelpNotices'))!);
    expect(
        missed.any((notice) =>
            notice['channel'] == 'agecare_incoming_help_missed_v1' &&
            notice['text'] == 'Tienes un pedido de ayuda sin revisar.'),
        isTrue);
  });

  for (final ending in ['silenciada', 'vencida', 'atendida', 'fallida']) {
    testWidgets(
        'actividad conserva respaldo sonoro con ayuda $ending y servicio denegado',
        (_) async {
      final agenda = AndroidCareAlarms();
      final channel = AndroidCareAlarms.channel;
      const activity = 1999893;
      addTearDown(() async {
        await channel.invokeMethod<void>('qaCareServiceDenied', false);
        await agenda.cancel(activity);
        await AndroidIncomingHelp.clear();
      });
      expect(await AndroidIncomingHelp.permitted(), isTrue);
      await channel.invokeMethod<void>('qaCareServiceDenied', true);
      final help = newRequestId();
      expect(
          await AndroidIncomingHelp.offer(
              help,
              DateTime.now()
                  .add(Duration(seconds: ending == 'vencida' ? 12 : 20))),
          isTrue);
      await waitUntil(() async =>
          await channel.invokeMethod<bool>('qaHelpPlaying') == true);
      await agenda.schedule(
          activity, DateTime.now().add(const Duration(seconds: 1)));
      await waitUntil(() async =>
          (await channel.invokeMapMethod<String, dynamic>('qaNotice')) != null);
      final backup = await channel.invokeMapMethod<String, dynamic>('qaNotice');
      expect(await channel.invokeMethod<bool>('qaHelpPlaying'), isTrue,
          reason:
              'La actividad debe dispararse mientras la ayuda tiene prioridad.');
      expect(backup!['channel'], 'agecare_care_alarm_v1');
      expect(backup['sound'], isNotNull);
      switch (ending) {
        case 'silenciada':
          await channel.invokeMethod<void>('qaHelpSilence');
        case 'atendida':
          await AndroidIncomingHelp.resolve(help);
        case 'fallida':
          await channel.invokeMethod<void>('qaHelpFail');
        case 'vencida':
          break;
      }
      await waitUntil(() async =>
          await channel.invokeMethod<bool>('qaHelpPlaying') == false);
      final remaining =
          await channel.invokeMapMethod<String, dynamic>('qaNotice');
      expect(remaining!['channel'], 'agecare_care_alarm_v1');
      expect(remaining['sound'], isNotNull);
    });
  }

  for (final action in ['qaHelpBody', 'qaHelpAttend']) {
    testWidgets('$action abre sin confirmar y conserva el aviso hasta resolver',
        (_) async {
      final channel = AndroidCareAlarms.channel;
      addTearDown(AndroidIncomingHelp.clear);
      final help = newRequestId();
      const patient = '00000000-0000-4000-8000-000000000001';
      expect(
          await AndroidIncomingHelp.offer(
              help, DateTime.now().add(const Duration(seconds: 20)),
              patient: patient),
          isTrue);
      await waitUntil(() async =>
          await channel.invokeMethod<bool>('qaHelpPlaying') == true);
      final notices = helpNotices(
          (await channel.invokeListMethod<dynamic>('qaHelpNotices'))!);
      expect(notices.single['body'], isTrue);
      await channel.invokeMethod<void>(action);
      await waitUntil(() async => await AndroidIncomingHelp.takeTap() == help);
      expect(await channel.invokeMethod<bool>('qaHelpPlaying'), isFalse);
      expect(await AndroidIncomingHelp.patient(help), patient);
      Future<List<dynamic>> missed() async => helpNotices(
              (await channel.invokeListMethod<dynamic>('qaHelpNotices'))!)
          .where((row) => row['id'] == help)
          .toList();
      expect(await missed(), hasLength(1));
      expect((await missed()).single['auto_cancel'], isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(await missed(), hasLength(1));
      await channel.invokeMethod<void>('qaHelpBody', true);
      await waitUntil(() async => await AndroidIncomingHelp.takeTap() == help);
      expect(await missed(), hasLength(1));
      await AndroidIncomingHelp.resolve(help);
      expect(await missed(), isEmpty);
    });
  }
}
