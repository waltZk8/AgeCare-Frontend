import 'package:agecare_app/core/reminders/local_notices.dart';
import 'package:agecare_app/core/reminders/mobile_push.dart';
import 'package:agecare_app/core/reminders/reminder_service.dart';
import 'package:agecare_app/core/storage/device_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android lee el permiso real y permite retirar una alarma local',
      (tester) async {
    final notices = LocalNotices();
    addTearDown(notices.dispose);
    expect(notices.android, true);
    final push = AndroidMobilePush(notices);
    final alarm = NativeReminderPort(notices);
    const expectedPermission =
        bool.fromEnvironment('QA_EXPECT_NOTIFICATION_PERMISSION');
    expect(await push.permission(ask: false), expectedPermission);
    expect(await alarm.allowed(), expectedPermission);

    const id = 998743;
    expect(await alarm.pendingIds(), isNot(contains(id)));
    addTearDown(() => alarm.cancel(id));
    await alarm.schedule(id, DateTime.now().add(const Duration(hours: 1)));
    expect(await alarm.pendingIds(), contains(id));
    await alarm.cancel(id);
    expect(await alarm.pendingIds(), isNot(contains(id)));
  });

  testWidgets('Android conserva la intención al bloquear avisos',
      (tester) async {
    final notices = LocalNotices();
    addTearDown(notices.dispose);
    final port = AndroidMobilePush(notices);
    const expectedPermission =
        bool.fromEnvironment('QA_EXPECT_NOTIFICATION_PERMISSION');
    expect(await port.permission(ask: false), expectedPermission);
    if (expectedPermission) return;

    const key = 'agecare_qa_blocked_push';
    const account = 'qa-notice-permission';
    await deviceStorage.write(key: key, value: account);
    addTearDown(() => deviceStorage.delete(key: key));
    var removals = 0;
    final push = MobilePush(
      port: port,
      config: () async => false,
      register: (_) async => fail('Un equipo bloqueado no debe registrarse.'),
      unregister: () async => removals++,
      readOwner: () => deviceStorage.read(key: key),
      saveOwner: (owner) => owner == null
          ? deviceStorage.delete(key: key)
          : deviceStorage.write(key: key, value: owner),
      refreshInbox: () {},
    );
    addTearDown(push.dispose);
    await push.bind(account);
    expect(push.permissionBlocked, true);
    expect(push.active, false);
    expect(push.preferred, true);
    expect(removals, 1);
    expect(await deviceStorage.read(key: key), endsWith(account));
  });
}
