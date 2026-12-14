import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/features/assistant/assistant_screen.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/patients/domain/patient_model.dart';
import 'package:agecare_app/features/patients/presentation/providers/patients_providers.dart';

void main() {
  testWidgets('respuesta previa al volver de segundo plano no reaparece',
      (t) async {
    final result = Completer<Map<String, dynamic>>();
    await t.pumpWidget(ProviderScope(overrides: [
      patientDetailProvider('qa').overrideWith((ref) async => PatientModel(
          id: 'qa', fullName: 'Persona ficticia', birthDate: DateTime(1950))),
      askAssistantProvider.overrideWithValue((p, q, c) => result.future),
    ], child: const MaterialApp(home: AssistantScreen(patientId: 'qa'))));
    await t.pumpAndSettle();
    await t.enterText(
        find.byKey(const Key('assistant-question')), 'Consulta ficticia');
    await t.ensureVisible(find.byKey(const Key('assistant-send')));
    await t.tap(find.byKey(const Key('assistant-send')));
    await t.pump();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    result.complete({'answer': 'Respuesta antigua'});
    await t.pumpAndSettle();
    expect(find.text('Respuesta antigua'), findsNothing);
    expect(t.takeException(), isNull);
  });
  Future<void> mount(WidgetTester t, AskAssistant ask,
      {bool denied = false, RoleType? role, String? initialQuestion}) async {
    await t.pumpWidget(ProviderScope(
        overrides: [
          patientDetailProvider('qa').overrideWith((ref) async {
            if (denied) throw StateError('Denied');
            return PatientModel(
                id: 'qa',
                fullName: 'Persona ficticia',
                birthDate: DateTime(1950),
                role: role);
          }),
          askAssistantProvider.overrideWithValue(ask)
        ],
        child: MaterialApp(
            home: AssistantScreen(
                patientId: 'qa', initialQuestion: initialQuestion))));
    await t.pumpAndSettle();
  }

  for (final role in [RoleType.family, RoleType.elder]) {
    testWidgets('accesos de signos envían la pregunta para ${role.name}',
        (t) async {
      final sent = <String>[];
      await mount(t, (_, body, __) async {
        sent.add(body['text'] as String);
        return {'answer': 'Respuesta local'};
      }, role: role);
      final sleep = role == RoleType.elder
          ? '¿Cómo dormí anoche?'
          : '¿Cómo durmió anoche?';
      for (final prompt in ['Resumen de hoy', 'Resumen de la semana', sleep]) {
        final chip = find.widgetWithText(ActionChip, prompt);
        expect(chip, findsOneWidget);
        await Scrollable.ensureVisible(t.element(chip), alignment: 0.5);
        await t.pumpAndSettle();
        await t.tap(chip.hitTestable());
        await t.pumpAndSettle();
      }
      expect(sent, ['Resumen de hoy', 'Resumen de la semana', sleep]);
    });
  }
  testWidgets('el encabezado muestra el aviso breve sin nombrar al proveedor',
      (t) async {
    await mount(t, (p, q, c) async => {});
    final heading =
        find.text('El asistente no reemplaza a un profesional de salud');
    expect(heading.hitTestable(), findsOneWidget);
    expect(t.widget<Text>(heading).style?.fontWeight, FontWeight.w700);
    expect(
        find
            .text(
                'Puede equivocarse: comprueba los registros antes de actuar. No envíes datos privados al asistente.')
            .hitTestable(),
        findsOneWidget);
    expect(find.textContaining('NVIDIA'), findsNothing);
  });

  testWidgets('sin acceso no muestra formulario ni consulta al proveedor',
      (t) async {
    var calls = 0;
    await mount(t, (p, q, c) async {
      calls++;
      return {};
    }, denied: true, initialQuestion: 'Resumen de signos de hoy');
    expect(find.byKey(const Key('assistant-question')), findsNothing);
    expect(calls, 0);
  });
  testWidgets('una apertura automática con asistente no disponible no reenvía',
      (t) async {
    var calls = 0;
    await mount(t, (p, q, c) async {
      calls++;
      throw const ApiException(
          statusCode: 503,
          code: 'AI_NOT_CONFIGURED',
          message: 'Asistente no habilitado');
    }, initialQuestion: 'Resumen de signos de hoy');
    expect(find.text('Asistente no habilitado'), findsOneWidget);
    await t.pumpAndSettle();
    expect(calls, 1);
  });
  testWidgets(
      'pregunta vacía no llama API y servidor no configurado informa sin inventar respuesta',
      (t) async {
    var calls = 0;
    await mount(t, (p, q, c) async {
      calls++;
      expect(p, 'qa');
      throw const ApiException(
          statusCode: 503,
          code: 'AI_NOT_CONFIGURED',
          message: 'Asistente no habilitado');
    });
    await t.tap(find.byKey(const Key('assistant-send')));
    await t.pumpAndSettle();
    expect(calls, 0);
    await t.enterText(
        find.byKey(const Key('assistant-question')), 'Consulta ficticia');
    await t.ensureVisible(find.byKey(const Key('assistant-send')));
    await t.tap(find.byKey(const Key('assistant-send')));
    await t.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('Asistente no habilitado'), findsOneWidget);
    expect(find.text('Fuentes consultadas'), findsNothing);
  });
  testWidgets('respuesta tardía al salir no repone información', (t) async {
    final result = Completer<Map<String, dynamic>>();
    await mount(t, (p, q, c) => result.future);
    await t.enterText(
        find.byKey(const Key('assistant-question')), 'Consulta ficticia');
    await t.ensureVisible(find.byKey(const Key('assistant-send')));
    await t.tap(find.byKey(const Key('assistant-send')));
    await t.pump();
    await t.pumpWidget(const SizedBox.shrink());
    result.complete({'answer': 'Dato ficticio'});
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
  testWidgets('el panel descarta una consulta de la cuenta anterior',
      (t) async {
    final session = _TestSession();
    final result = Completer<Map<String, dynamic>>();
    await t.pumpWidget(ProviderScope(
        overrides: [
          sessionProvider.overrideWith(() => session),
          patientDetailProvider('qa').overrideWith((_) async => PatientModel(
              id: 'qa',
              fullName: 'Persona ficticia',
              birthDate: DateTime(1950))),
          askAssistantProvider
              .overrideWithValue((p, q, cancel) => result.future),
        ],
        child: const MaterialApp(
            home: AssistantScreen(patientId: 'qa', inSheet: true))));
    await t.pumpAndSettle();
    await t.enterText(
        find.byKey(const Key('assistant-question')), 'Consulta de otra cuenta');
    await t.tap(find.byKey(const Key('assistant-send')));
    await t.pump();
    await session.logout();
    result.complete({'answer': 'Respuesta de otra cuenta'});
    await t.pumpAndSettle();
    expect(find.text('Consulta de otra cuenta'), findsNothing);
    expect(find.text('Respuesta de otra cuenta'), findsNothing);
    expect(t.takeException(), isNull);
  });
}

class _TestSession extends SessionController {
  @override
  Future<SessionUser?> build() async => const SessionUser(
      id: 'qa',
      fullName: 'QA',
      email: 'qa@example.com',
      profile: RoleType.family,
      emailVerified: true);

  @override
  Future<void> logout() async => state = const AsyncData(null);
}
