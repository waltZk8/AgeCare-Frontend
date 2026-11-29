import 'dart:convert';

import 'package:agecare_app/core/reminders/mobile_push.dart';
import 'package:agecare_app/core/reminders/reminder_service.dart';
import 'package:agecare_app/core/storage/device_storage.dart';
import 'package:agecare_app/core/storage/token_storage.dart';
import 'package:agecare_app/features/entertainment/entertainment_progress.dart';
import 'package:agecare_app/features/photos/photo_recovery.dart';
import 'package:agecare_app/features/settings/accessibility_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _reminders = 'agecare_review_reminders_v1';
const _accessibility = 'agecare_accessibility_v1';
const _owner = 'agecare_mobile_push_owner_v1';
const _session = 'agecare_session_v2';

Future<void> _preserveFixtureKeys(String account) async {
  final original = <String, String?>{
    for (final key in [
      _reminders,
      _accessibility,
      _owner,
      _session,
      'agecare_entertainment_v1_${Uri.encodeComponent(account)}',
    ])
      key: await deviceStorage.read(key: key),
  };
  addTearDown(() async {
    for (final entry in original.entries) {
      final value = entry.value;
      if (value == null) {
        await deviceStorage.delete(key: entry.key);
      } else {
        await deviceStorage.write(key: entry.key, value: value);
      }
    }
  });
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('recuperar foto y leer sesión conserva las otras preferencias',
      (tester) async {
    await recoverAndroidPhoto();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final account = 'qa-isolation-${DateTime.now().microsecondsSinceEpoch}';
    await _preserveFixtureKeys(account);
    final reminders = SecureReminderStore();
    final preferences = DevicePreferenceStore();
    final games = container.read(entertainmentStorageProvider);
    final tokens = TokenStorage();

    await reminders.write('recordatorios-qa');
    await preferences.write('accesibilidad-qa');
    await games.write(account, 'juegos-qa');
    await saveDevicePushOwner(account);
    await tokens.saveTokens(
        accessToken: 'qa-access', refreshToken: 'qa-refresh');
    expect(await tokens.refreshToken, 'qa-refresh');
    expect(await reminders.read(), 'recordatorios-qa');
    expect(await preferences.read(), 'accesibilidad-qa');
    expect(await games.read(account), 'juegos-qa');
    expect(await readDevicePushOwner(), account);
  });

  testWidgets(
      'actualización recupera valores migrados y aún en formato anterior',
      (tester) async {
    await recoverAndroidPhoto();
    final account = 'qa-upgrade-${DateTime.now().microsecondsSinceEpoch}';
    await _preserveFixtureKeys(account);
    final container = ProviderContainer();
    addTearDown(container.dispose);

    // The previous app selected the photo file first. These default calls
    // then inherited that name in the native plugin.
    const oldDefault = FlutterSecureStorage();
    const oldSession = FlutterSecureStorage(
        aOptions: AndroidOptions(encryptedSharedPreferences: true));
    await oldDefault.write(key: _reminders, value: 'recordatorios-previos');
    await oldDefault.write(key: _accessibility, value: 'accesibilidad-previa');
    await oldDefault.write(
        key: 'agecare_entertainment_v1_${Uri.encodeComponent(account)}',
        value: 'juegos-previos');
    await oldSession.write(
        key: _session,
        value: jsonEncode({
          'access_token': 'qa-access-previo',
          'refresh_token': 'qa-refresh-previo',
        }));
    // Reading the old session moved the first entries. A subsequent write
    // with the default options leaves a value still waiting to be moved.
    expect(await oldSession.read(key: _session), isNotNull);
    await oldDefault.write(key: _owner, value: account);

    expect(await TokenStorage().readTokens(), {
      'access_token': 'qa-access-previo',
      'refresh_token': 'qa-refresh-previo',
    });
    expect(await SecureReminderStore().read(), 'recordatorios-previos');
    expect(await DevicePreferenceStore().read(), 'accesibilidad-previa');
    expect(await container.read(entertainmentStorageProvider).read(account),
        'juegos-previos');
    expect(await readDevicePushOwner(), account);
  });
}
