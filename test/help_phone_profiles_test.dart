import 'package:agecare_app/core/reminders/local_notices.dart';
import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/reminders/care_alarm.dart';
import 'package:agecare_app/core/reminders/incoming_help.dart';
import 'package:agecare_app/core/reminders/mobile_push.dart';
import 'package:agecare_app/core/reminders/reminder_service.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/notifications/phone_setup_screen.dart';
import 'package:agecare_app/features/patients/domain/patient_model.dart';
import 'package:agecare_app/features/patients/presentation/providers/patients_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/reminder_fakes.dart';

class _Profile extends SessionController {
  _Profile(this.role);
  final RoleType role;
  @override
  Future<SessionUser?> build() async => SessionUser(
      id: 'qa',
      fullName: 'Cuenta QA',
      email: 'qa@example.invalid',
      profile: role,
      emailVerified: true);
}

class _Push implements MobilePushPort {
  @override
  bool get supported => true;
  @override
  Future<bool> initialize() async => true;
  @override
  Future<bool> permission({required bool ask}) async => true;
  @override
  Future<void> openNotificationSettings() async {}
  @override
  Future<String?> token() async => 'fixture';
  @override
  Future<void> deleteToken() async {}
  @override
  Stream<String> get refreshes => const Stream.empty();
  @override
  Stream<PhoneNotice> get foreground => const Stream.empty();
  @override
  Stream<void> get taps => const Stream.empty();
  @override
  Future<bool> openedInitially() async => false;
  @override
  Future<void> show(PhoneNotice notice) async {}
  @override
  Future<void> clear() async {}
}

void main() {
  for (final entry in [
    (RoleType.elder, false, false),
    (RoleType.family, false, true),
    (RoleType.caregiver, false, true),
    (RoleType.doctor, false, false),
    (RoleType.doctor, true, true),
  ]) {
    testWidgets(
        'preparación de ayuda para ${entry.$1.name}, médico habilitado ${entry.$2}',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              AndroidCareAlarms.channel, (_) async => true);
      addTearDown(() => TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AndroidCareAlarms.channel, null));
      final reminders = ReminderService(
          port: FakeReminderPort(),
          store: MemoryReminders(),
          load: (_) async => []);
      addTearDown(reminders.dispose);
      await reminders.bind('qa');
      final push = MobilePush(
          port: _Push(),
          config: () async => true,
          refreshInbox: () {},
          register: (_) async {},
          unregister: () async {},
          readOwner: () async => null,
          saveOwner: (_) async {});
      await tester.pumpWidget(ProviderScope(
          overrides: [
            sessionProvider.overrideWith(() => _Profile(entry.$1)),
            reminderServiceProvider.overrideWithValue(reminders),
            mobilePushProvider.overrideWith((_) => push),
            helpEligibilityProvider.overrideWith((_) async => entry.$2),
            myPatientsProvider.overrideWith((_) async => [
                  PatientModel.fromJson({
                    'id': 'circle',
                    'patient_id': 'circle',
                    'full_name': 'Círculo QA',
                    'role': entry.$1.name
                  }),
                ]),
          ],
          child: const MaterialApp(
              home: PhoneSetupScreen(initialPatient: 'circle'))));
      await tester.pumpAndSettle();
      if (entry.$3) {
        await tester.scrollUntilVisible(
            find.text('Probar alerta de ayuda'), 400);
        expect(find.text('Probar alerta de ayuda'), findsOneWidget);
      } else {
        await tester.drag(find.byType(ListView).first, const Offset(0, -2000));
        await tester.pumpAndSettle();
        expect(find.text('Probar alerta de ayuda'), findsNothing);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
