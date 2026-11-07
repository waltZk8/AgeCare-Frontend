import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:agecare_app/main.dart';
import 'package:agecare_app/core/config/app_config.dart';
import 'package:agecare_app/core/storage/token_storage.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (const bool.fromEnvironment('MOBILE_QA')) {
    final startedAt = DateTime.now().toUtc().toIso8601String();
    final result =
        File('${Directory.systemTemp.path}/agecare-revocation-result.json');
    binding.allTestsPassed.future.then((passed) async {
      await result.writeAsString(
          jsonEncode({
            'passed': passed,
            'started_at': startedAt,
            'finished_at': DateTime.now().toUtc().toIso8601String(),
            'failures': binding.failureMethodsDetails
                .map((failure) => failure.toString())
                .toList()
          }),
          flush: true);
    });
  }

  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    final until = DateTime.now().add(const Duration(seconds: 35));
    while (DateTime.now().isBefore(until)) {
      await tester.pump(const Duration(milliseconds: 200));
      final exception = tester.takeException();
      if (exception != null) throw exception;
      if (finder.evaluate().isNotEmpty) return;
    }
    fail('No apareció el elemento esperado: $finder');
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> login(WidgetTester tester, String role) async {
    await waitFor(tester, find.byKey(const Key('login-email')));
    await tester.enterText(
        find.byKey(const Key('login-email')), '$role.qa@example.com');
    await tester.enterText(
        find.byKey(const Key('login-password')), 'AgeCareTest123!');
    await tap(tester, find.byKey(const Key('login-submit')));
    await waitFor(tester, find.text('Hola, QA móvil $role'));
    await waitFor(tester, find.text('Persona móvil QA'));
  }

  Future<void> logout(WidgetTester tester) async {
    await tap(tester, find.byTooltip('Mi cuenta'));
    await waitFor(tester, find.byKey(const Key('logout')));
    await tap(tester, find.byKey(const Key('logout')));
    await waitFor(tester, find.byKey(const Key('login-email')));
  }

  testWidgets('Retirar acceso elimina chat y borrador del círculo en Android',
      (tester) async {
    expect(AppConfig.apiBaseUrl, 'http://10.0.2.2:8741');
    expect(const bool.fromEnvironment('MOBILE_QA'), true);
    final api = Dio(BaseOptions(baseUrl: '${AppConfig.apiBaseUrl}/api/v1'));
    final access = (await api.post('/auth/login', data: {
      'email': 'family.qa@example.com',
      'password': 'AgeCareTest123!'
    }))
        .data;
    api.options.headers['Authorization'] = 'Bearer ${access['access_token']}';
    final name = 'Retiro QA móvil ${DateTime.now().millisecondsSinceEpoch}';
    final created = (await api.post('/patients', data: {
      'full_name': name,
      'birth_date': '1950-05-15',
      'conditions': <String>[]
    }))
        .data;
    final id = created['patient_id'];
    final invite = (await api.post('/patients/$id/invitations',
            data: {'email': 'caregiver.qa@example.com', 'role': 'caregiver'}))
        .data;
    final storage = TokenStorage();
    await storage.clear();
    await tester
        .pumpWidget(ProviderScope(key: UniqueKey(), child: const AgeCareApp()));
    await login(tester, 'caregiver');
    await tap(tester, find.text('Aceptar una invitación'));
    await tester.enterText(find.byKey(const Key('invitation-input')),
        invite['invitation_url'] as String);
    await tap(tester, find.byKey(const Key('invitation-preview')));
    await waitFor(tester, find.text('Persona: $name'));
    await tap(tester, find.byKey(const Key('invitation-accept')));
    await waitFor(tester, find.text(name));
    await tap(tester, find.text(name));
    await tap(tester, find.byKey(const Key('circle-tab-chat')));
    await waitFor(tester, find.byKey(const Key('chat-draft')));
    final message = 'No debe quedar visible $name';
    await tester.enterText(find.byKey(const Key('chat-draft')), message);
    await tap(tester, find.byKey(const Key('chat-send')));
    await waitFor(tester, find.text(message));
    await tester.enterText(
        find.byKey(const Key('chat-draft')), 'Borrador privado QA');
    final archived =
        (await api.post('/patients/$id/archive', data: {'version': 1})).data;
    await tap(tester, find.byKey(const Key('chat-refresh')));
    await waitFor(tester,
        find.text('Este círculo ya no está disponible para tu cuenta.'));
    expect(find.text(message), findsNothing);
    expect(find.text('Borrador privado QA'), findsNothing);
    expect(find.byKey(const Key('chat-draft')), findsNothing);
    expect(find.byKey(const Key('circle-tab-chat')), findsNothing);
    expect(find.text(name), findsNothing);
    await tap(tester, find.text('Volver y actualizar círculos'));
    await waitFor(tester, find.text('Hola, QA móvil caregiver'));
    expect(find.text(name), findsNothing);
    // Se conserva la ficha ficticia y su historial; restaurar no borra datos.
    await api
        .post('/patients/$id/restore', data: {'version': archived['version']});
    await logout(tester);
    await api
        .post('/auth/logout', data: {'refresh_token': access['refresh_token']});
    api.close();
  }, timeout: const Timeout(Duration(minutes: 4)));
}
