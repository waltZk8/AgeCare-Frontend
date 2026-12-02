import 'package:agecare_app/core/reminders/care_alarm.dart';
import 'package:agecare_app/core/reminders/local_notices.dart';
import 'package:agecare_app/core/reminders/reminder_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

Future<T> _wait<T>(Future<T?> Function() read) async {
  final end = DateTime.now().add(const Duration(seconds: 22));
  do {
    final result = await read();
    if (result != null) return result;
    await Future<void>.delayed(const Duration(milliseconds: 200));
  } while (DateTime.now().isBefore(end));
  throw StateError('No llegó la señal nativa en el plazo de prueba.');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android programa, pospone, detiene y abre desde el aviso real',
      (_) async {
    final local = LocalNotices();
    addTearDown(local.dispose);
    final native = NativeReminderPort(local);
    final alarms = AndroidCareAlarms();
    expect(native.supportsAlarm, true,
        reason: 'Usar Android con APK de depuración.');
    expect(await native.allowed(), true,
        reason: 'Permitir notificaciones para la app QA.');
    expect(await native.exactAllowed(), true,
        reason: 'Permitir alarmas exactas para la app QA.');
    const test = AndroidCareAlarms.testId;
    const care = 1999870;
    const open = 1999871;
    const other = 1999872;
    addTearDown(() async {
      for (final id in [test, care, open, other]) {
        await alarms.cancel(id);
      }
    });
    Future<void> program(int id, {bool sample = false}) =>
        native.scheduleAlarm(id, DateTime.now().add(const Duration(seconds: 2)),
            test: sample);
    Future<Map<String, dynamic>> notice() => _wait(() =>
        AndroidCareAlarms.channel.invokeMapMethod<String, dynamic>('qaNotice'));
    Future<void> perform(String action) =>
        AndroidCareAlarms.channel.invokeMethod('qaAction', action);
    await program(test, sample: true);
    expect((await native.pendingIds()).contains(test), true);
    final sample = await notice();
    expect(sample['channel'], 'agecare_care_player_v1');
    expect(sample['title'], contains('Prueba'));
    expect(sample['actions'], ['Detener', 'Posponer 10 min', 'Abrir']);
    await perform('Posponer 10 min');
    await _wait(
        () async => (await alarms.phases())[test] == 'snoozed' ? true : null);
    await program(care);
    expect((await notice())['title'], 'AgeCare · Alarma');
    await perform('Detener');
    await _wait(
        () async => (await alarms.phases()).containsKey(care) ? null : true);
    expect((await alarms.phases())[test], 'snoozed');
    final together = DateTime.now().add(const Duration(seconds: 2));
    await native.scheduleAlarm(open, together);
    await native.scheduleAlarm(other, together);
    await notice();
    await _wait(() async {
      final phases = await alarms.phases();
      return phases[open] == 'ringing' && phases[other] == 'ringing'
          ? true
          : null;
    });
    await perform('Abrir');
    expect(
        await _wait(AndroidCareAlarms.takeTap), unorderedEquals([open, other]));
    expect((await alarms.phases()).containsKey(open), false);
    expect((await alarms.phases()).containsKey(other), false);
  });

  testWidgets(
      'descartar el aviso real detiene el reproductor y deja aviso silencioso',
      (_) async {
    final alarms = AndroidCareAlarms();
    const id = 1999873;
    addTearDown(() => alarms.cancel(id));
    expect(await alarms.allowed(), true);
    await alarms.schedule(id, DateTime.now().add(const Duration(seconds: 2)));
    await _wait(() async =>
        await AndroidCareAlarms.channel.invokeMethod<bool>('qaPlaying') == true
            ? true
            : null);
    await AndroidCareAlarms.channel.invokeMethod('qaDismiss');
    final missed = await _wait(() => AndroidCareAlarms.channel
        .invokeMapMethod<String, dynamic>('qaNotice', true));
    expect(missed['channel'], 'agecare_care_unreviewed_v1');
    expect(missed['text'], 'Tienes un recordatorio sin revisar');
    expect(
        await AndroidCareAlarms.channel.invokeMethod<bool>('qaPlaying'), false);
    expect(await AndroidCareAlarms.channel.invokeMapMethod('qaNotice'), isNull);
    expect((await alarms.phases())[id], 'missed');
    expect(await alarms.pending(), isNot(contains(id)));
    await AndroidCareAlarms.channel.invokeMethod('qaDismiss', true);
    await _wait(
        () async => (await alarms.phases()).containsKey(id) ? null : true);
  });

  testWidgets(
      'el rearmado recupera una solicitud nativa borrada y no revive la detenida',
      (_) async {
    final alarms = AndroidCareAlarms();
    const id = 1999874;
    addTearDown(() => alarms.cancel(id));
    expect(await alarms.allowed(), true);
    await alarms.schedule(id, DateTime.now().add(const Duration(seconds: 6)));
    expect(await alarms.pending(), contains(id));
    await AndroidCareAlarms.channel.invokeMethod('qaDropRequest', id);
    expect((await alarms.phases())[id], 'scheduled');
    expect(await alarms.pending(), isNot(contains(id)));
    await alarms.rearm();
    await alarms.rearm();
    expect(await alarms.pending(), contains(id));
    await _wait(() async =>
        await AndroidCareAlarms.channel.invokeMethod<bool>('qaPlaying') == true
            ? true
            : null);
    await AndroidCareAlarms.channel.invokeMethod('qaAction', 'Detener');
    await _wait(
        () async => (await alarms.phases()).containsKey(id) ? null : true);
    await alarms.rearm();
    expect((await alarms.phases()).containsKey(id), false);
    expect(await alarms.pending(), isNot(contains(id)));
  });
}
