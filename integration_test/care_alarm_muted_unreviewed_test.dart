import 'package:agecare_app/core/reminders/care_alarm.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

Future<void> _waitUntil(Future<bool> Function() check) async {
  final end = DateTime.now().add(const Duration(seconds: 22));
  do {
    if (await check()) return;
    await Future<void>.delayed(const Duration(milliseconds: 200));
  } while (DateTime.now().isBefore(end));
  fail('Android no confirmó el estado esperado dentro del plazo.');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('bloquear el canal sin revisar deja sonar la alarma real',
      (_) async {
    final alarms = AndroidCareAlarms();
    expect(AndroidCareAlarms.supported, isTrue);
    expect(await alarms.unreviewedChannelEnabled(), isFalse,
        reason: 'Desactiva solo «Recordatorios sin revisar» en Android.');
    expect(await alarms.allowed(), isTrue,
        reason: 'La alarma debe seguir permitida con ese canal bloqueado.');

    const id = 1999875;
    addTearDown(() => alarms.cancel(id));
    await alarms.schedule(id, DateTime.now().add(const Duration(seconds: 2)));
    expect(await alarms.pending(), contains(id));

    final native = AndroidCareAlarms.channel;
    await _waitUntil(
        () async => await native.invokeMethod<bool>('qaPlaying') == true);
    final notice = await native.invokeMapMethod<String, dynamic>('qaNotice');
    expect(notice?['actions'], ['Detener', 'Posponer 10 min', 'Abrir']);

    await native.invokeMethod('qaDismiss');
    await _waitUntil(() async => (await alarms.phases())[id] == 'missed');
    expect(await native.invokeMethod<bool>('qaPlaying'), isFalse);
    expect(await native.invokeMapMethod('qaNotice', true), isNull);
  });
}
