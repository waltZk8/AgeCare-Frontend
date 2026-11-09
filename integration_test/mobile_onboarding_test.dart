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
        File('${Directory.systemTemp.path}/agecare-onboarding-result.json');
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
    await waitFor(
        tester,
        find.text(role == 'elder'
            ? '¡Hola, QA móvil elder!'
            : 'Hola, QA móvil $role'));
    if (role != 'elder') await waitFor(tester, find.text('Persona móvil QA'));
  }

  Future<void> logout(WidgetTester tester) async {
    await tap(tester, find.byTooltip('Mi cuenta'));
    await waitFor(tester, find.byKey(const Key('logout')));
    await tap(tester, find.byKey(const Key('logout')));
    await waitFor(tester, find.byKey(const Key('login-email')));
  }

  testWidgets(
      'Android realiza onboarding y respeta perfiles con API local real',
      (tester) async {
    // Este test se niega a escribir en producción.
    expect(AppConfig.apiBaseUrl, 'http://10.0.2.2:8741');
    expect(const bool.fromEnvironment('MOBILE_QA'), isTrue,
        reason: 'Usar la instalación Android QA separada');
    final chatText = 'Chat móvil QA ${DateTime.now().millisecondsSinceEpoch}';
    final storage = TokenStorage();
    await storage.clear();
    await tester
        .pumpWidget(ProviderScope(key: UniqueKey(), child: const AgeCareApp()));
    await waitFor(tester, find.byKey(const Key('login-email')));

    await tester.enterText(
        find.byKey(const Key('login-email')), 'family.qa@example.com');
    await tester.enterText(
        find.byKey(const Key('login-password')), 'Incorrecta123');
    await tap(tester, find.byKey(const Key('login-submit')));
    await waitFor(tester, find.text('Correo o contraseña incorrectos.'));

    await login(tester, 'family');
    expect(find.text('Ficha privada QA'), findsOneWidget);
    expect(find.byKey(const Key('create-patient')), findsOneWidget);
    await tap(tester, find.text('Persona móvil QA'));
    await waitFor(tester, find.byKey(const Key('home-caregivers')));
    await tap(tester, find.byKey(const Key('circle-tab-chat')));
    await waitFor(tester, find.byKey(const Key('chat-draft')));
    await tester.enterText(find.byKey(const Key('chat-draft')), chatText);
    await tap(tester, find.byKey(const Key('circle-tab-more')));
    await waitFor(tester, find.text('Tienes un mensaje pendiente'));
    await tap(tester, find.text('Seguir aquí'));
    expect(find.byKey(const Key('chat-draft')), findsOneWidget);
    await tap(tester, find.byKey(const Key('chat-send')));
    await waitFor(tester, find.text(chatText));
    await tap(tester, find.byKey(const Key('circle-tab-more')));
    await tap(tester, find.text('Mi círculo'));
    await waitFor(tester, find.text('QA móvil doctor'));
    expect(find.text('QA móvil caregiver'), findsOneWidget);
    expect(find.text('QA móvil elder'), findsOneWidget);
    await tap(tester, find.byTooltip('Atrás'));

    // Recrear la app conserva la identidad mediante almacenamiento seguro.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester
        .pumpWidget(ProviderScope(key: UniqueKey(), child: const AgeCareApp()));
    await waitFor(tester, find.text('Hola, QA móvil family'));
    await waitFor(tester, find.byKey(const Key('create-patient')));

    final name =
        'Persona creada móvil ${DateTime.now().millisecondsSinceEpoch}';
    await tap(tester, find.byKey(const Key('create-patient')));
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, name);
    await tap(tester, find.text('Toca para seleccionar'));
    await waitFor(tester, find.text('ACEPTAR'));
    await tap(tester, find.text('ACEPTAR'));
    await tap(tester, find.widgetWithText(ElevatedButton, 'Crear paciente'));
    await waitFor(tester, find.text(name));

    final http = Dio(BaseOptions(
        baseUrl: '${AppConfig.apiBaseUrl}/api/v1',
        headers: {'Authorization': 'Bearer ${await storage.accessToken}'}));
    final list = (await http.get('/patients')).data['items'] as List<dynamic>;
    final created = list
        .cast<Map<String, dynamic>>()
        .firstWhere((p) => p['full_name'] == name);
    final privateId = list
        .cast<Map<String, dynamic>>()
        .firstWhere((p) => p['full_name'] == 'Ficha privada QA')['patient_id'];
    final sharedId = list
        .cast<Map<String, dynamic>>()
        .firstWhere((p) => p['full_name'] == 'Persona móvil QA')['patient_id'];
    final invitation = (await http.post(
            '/patients/${created['patient_id']}/invitations',
            data: {'email': 'caregiver.qa@example.com', 'role': 'caregiver'}))
        .data;
    final url = invitation['invitation_url'] as String;
    await logout(tester);
    expect(await storage.readTokens(), isNull);

    await login(tester, 'caregiver');
    expect(find.byKey(const Key('create-patient')), findsNothing);
    expect(find.text('Ficha privada QA'), findsNothing);
    await tap(tester, find.text('Aceptar una invitación'));
    await tester.enterText(find.byKey(const Key('invitation-input')), url);
    await tap(tester, find.byKey(const Key('invitation-preview')));
    await waitFor(tester, find.text('Persona: $name'));
    expect(find.text('Cuenta: caregiver.qa@example.com'), findsOneWidget);
    await tap(tester, find.byKey(const Key('invitation-accept')));
    await waitFor(tester, find.text(name));
    await tap(tester, find.text('Persona móvil QA'));
    await tap(tester, find.byKey(const Key('circle-tab-chat')));
    await waitFor(tester, find.text(chatText));
    await tester.enterText(
        find.byKey(const Key('chat-draft')), 'Cuidador responde $chatText');
    await tap(tester, find.byKey(const Key('chat-send')));
    await waitFor(tester, find.text('Cuidador responde $chatText'));
    await tap(tester, find.byTooltip('Atrás'));
    await logout(tester);

    for (final role in ['doctor', 'elder']) {
      await login(tester, role);
      expect(find.byKey(const Key('create-patient')), findsNothing);
      expect(find.text('Ficha privada QA'), findsNothing);
      if (role != 'elder') await tap(tester, find.text('Persona móvil QA'));
      if (role == 'elder') {
        await tap(tester, find.byKey(const Key('circle-tab-members')));
        await tap(tester, find.text('Escribir a mi familia'));
      } else {
        await tap(tester, find.byKey(const Key('circle-tab-chat')));
      }
      await waitFor(tester, find.text(chatText));
      if (role == 'doctor') {
        await waitFor(tester,
            find.text('Tu permiso en este círculo es de solo lectura.'));
        expect(find.byKey(const Key('chat-draft')), findsNothing);
      } else {
        await tester.enterText(find.byKey(const Key('chat-draft')),
            'Adulto mayor responde $chatText');
        await tap(tester, find.byKey(const Key('chat-send')));
        await waitFor(tester, find.text('Adulto mayor responde $chatText'));
      }
      final guarded = Dio(BaseOptions(
          baseUrl: '${AppConfig.apiBaseUrl}/api/v1',
          headers: {'Authorization': 'Bearer ${await storage.accessToken}'},
          validateStatus: (status) => status != null && status < 500));
      final denied = await guarded.post('/patients', data: {
        'full_name': 'Ficha no autorizada',
        'birth_date': '1950-05-15',
        'conditions': <String>[]
      });
      expect(denied.statusCode, 403);
      final privateChat = await guarded.get('/patients/$privateId/messages');
      expect(privateChat.statusCode, 403);
      if (role == 'doctor') {
        final forbidden = await guarded.post('/patients/$sharedId/messages',
            data: {'text': 'Envío médico no permitido'});
        expect(forbidden.statusCode, 403);
      }
      guarded.close();
      await tap(tester, find.byTooltip('Mis círculos'));
      await logout(tester);
    }

    // El registro no introduce una cuenta sin confirmar en la ficha de otro usuario.
    await tap(tester, find.text('Crear una cuenta'));
    await waitFor(tester, find.text('Crea tu cuenta AgeCare'));
    final registration = find.byType(TextFormField);
    await tester.enterText(registration.at(0), 'Registro QA móvil');
    await tester.enterText(registration.at(1),
        'mobile.qa.${DateTime.now().millisecondsSinceEpoch}@example.com');
    await tester.enterText(registration.at(3), 'AgeCareTest123!');
    await tester.enterText(registration.at(4), 'AgeCareTest123!');
    await tap(tester, find.widgetWithText(ElevatedButton, 'Crear cuenta'));
    await waitFor(tester, find.text('Confirma tu correo para continuar'));
    expect(find.byKey(const Key('create-patient')), findsNothing);
    await tap(tester, find.byKey(const Key('logout')));
    await waitFor(tester, find.byKey(const Key('login-email')));
    http.close();
  }, timeout: const Timeout(Duration(minutes: 5)));
}
