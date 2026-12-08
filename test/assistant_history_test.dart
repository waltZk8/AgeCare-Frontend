// Conversaciones guardadas, «Preguntar sobre esto» y respuestas en el chat.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/assistant/assistant_screen.dart';
import 'package:agecare_app/features/chat/data/chat_repository.dart';
import 'package:agecare_app/features/patients/domain/patient_model.dart';
import 'package:agecare_app/features/patients/presentation/providers/patients_providers.dart';

void main() {
  Future<void> mount(WidgetTester t, List<Map<String, dynamic>> requests,
      {AssistantTopic? about}) async {
    await t.pumpWidget(ProviderScope(
        overrides: [
          patientDetailProvider('qa').overrideWith((_) async => PatientModel(
              id: 'qa',
              fullName: 'Persona ficticia',
              birthDate: DateTime(1950))),
          askAssistantProvider.overrideWithValue((_, message, cancel) async {
            requests.add(message);
            return {'answer': 'Respuesta de prueba', 'conversation_id': 'c-1'};
          }),
          readAssistantProvider
              .overrideWithValue((path) async => path.endsWith('/conversations')
                  ? {
                      'items': [
                        {
                          'conversation_id': 'c-9',
                          'title': 'Tomas de ayer',
                          'last_message_at': '2026-12-06T10:00:00-03:00'
                        }
                      ]
                    }
                  : {
                      'items': [
                        {'sender': 'user', 'text': 'Pregunta guardada'},
                        {'sender': 'assistant', 'text': 'Respuesta guardada'}
                      ]
                    })
        ],
        child:
            MaterialApp(home: AssistantScreen(patientId: 'qa', about: about))));
    await t.pumpAndSettle();
  }

  Future<void> ask(WidgetTester t, String text) async {
    await t.enterText(find.byKey(const Key('assistant-question')), text);
    await t.tap(find.byKey(const Key('assistant-send')));
    await t.pumpAndSettle();
  }

  testWidgets('envía el registro elegido una vez y conserva la conversación',
      (t) async {
    final requests = <Map<String, dynamic>>[];
    await mount(t, requests,
        about: const AssistantTopic(kind: 'vital', id: 'v-1', label: 'Pulso'));
    expect(find.text('Sobre: Pulso'), findsOneWidget);
    await ask(t, 'Explícame');
    await ask(t, '¿Y ayer?');
    expect(requests.first['context_ref'], {'kind': 'vital', 'id': 'v-1'});
    expect(requests.first.containsKey('conversation_id'), isFalse);
    expect(requests.last['conversation_id'], 'c-1');
    expect(requests.last.containsKey('context_ref'), isFalse);
  });

  testWidgets('abre una conversación anterior y empieza otra', (t) async {
    final requests = <Map<String, dynamic>>[];
    await mount(t, requests);
    await t.tap(find.byKey(const Key('assistant-history')));
    await t.pumpAndSettle();
    await t.tap(find.text('Tomas de ayer'));
    await t.pumpAndSettle();
    expect(find.text('Respuesta guardada'), findsOneWidget);
    await ask(t, '¿Y mañana?');
    expect(requests.single['conversation_id'], 'c-9');
    await t.tap(find.byKey(const Key('assistant-new')));
    await t.pumpAndSettle();
    expect(find.text('Respuesta guardada'), findsNothing);
  });

  test('la respuesta del asistente no se muestra como de una persona', () {
    final message = ChatMessage.fromJson({
      'message_id': 'm',
      'author': 'Asistente AgeCare',
      'author_role': 'elder',
      'is_assistant': true,
      'text': 'Texto',
      'created_at': '2026-12-07T10:00:00Z',
      'is_mine': false
    });
    expect(message.authorLabel, 'Asistente AgeCare · respuesta automática');
  });
}
