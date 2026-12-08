// Chat del asistente: sugerencia inicial, historial y aviso de limite.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/patients/domain/patient_model.dart';
import 'package:agecare_app/features/patients/presentation/providers/patients_providers.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/features/assistant/assistant_screen.dart';

void main() {
  testWidgets('La sugerencia inicia el chat y la repregunta conserva el turno',
      (t) async {
    final requests = <Map<String, dynamic>>[];
    await t.pumpWidget(ProviderScope(overrides: [
      patientDetailProvider('qa').overrideWith((_) async => PatientModel(
          id: 'qa', fullName: 'Persona ficticia', birthDate: DateTime(1950))),
      askAssistantProvider.overrideWithValue((_, message, cancel) async {
        requests.add(message);
        if (requests.length == 2) {
          throw const ApiException(
              statusCode: 429, code: 'RATE_LIMITED', message: 'Límite');
        }
        return {'answer': 'Respuesta de prueba'};
      })
    ], child: const MaterialApp(home: AssistantScreen(patientId: 'qa'))));
    await t.pumpAndSettle();
    const prompt = '¿Qué medicinas tiene hoy?';
    await t.tap(find.text(prompt));
    await t.pumpAndSettle();
    expect(requests.single['text'], prompt);
    expect(requests.single['history'], isEmpty);
    expect(find.text('Respuesta de prueba'), findsOneWidget);
    await t.enterText(
        find.byKey(const Key('assistant-question')), '¿Y mañana?');
    await t.tap(find.byKey(const Key('assistant-send')));
    await t.pumpAndSettle();
    expect(requests.last['history'], [
      {'role': 'user', 'content': prompt},
      {'role': 'assistant', 'content': 'Respuesta de prueba'}
    ]);
    expect(find.textContaining('40 mensajes por hora'), findsOneWidget);
  });
}
