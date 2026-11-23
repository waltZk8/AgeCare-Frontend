import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/providers/core_providers.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/moderation/report_action.dart';
import 'package:agecare_app/features/support/support_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Family extends SessionController {
  @override
  Future<SessionUser?> build() async => const SessionUser(
      id: 'family',
      fullName: 'QA',
      email: 'family@example.invalid',
      profile: RoleType.family,
      emailVerified: true);
}

Future<void> mount(WidgetTester tester, Widget screen,
    Object? Function(RequestOptions) api) async {
  final dio = Dio();
  dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
    handler.resolve(
        Response(requestOptions: request, statusCode: 200, data: api(request)));
  }));
  final client = ApiClient(dioClient: dio);
  final container = ProviderContainer(overrides: [
    apiClientProvider.overrideWithValue(client),
    sessionProvider.overrideWith(_Family.new),
  ]);
  addTearDown(container.dispose);
  addTearDown(client.dispose);
  await container.read(sessionProvider.future);
  await tester.pumpWidget(UncontrolledProviderScope(
      container: container, child: MaterialApp(home: screen)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('console survey opens on resolution even without a reply',
      (t) async {
    final ticket = <String, dynamic>{
      'id': 'qa',
      'subject': 'Caso QA',
      'message': 'Mensaje',
      'ticket_number': 1482,
      'reply': 'Respuesta QA',
      'can_rate': false,
    };
    await mount(
        t,
        const SupportScreen(),
        (_) => {
              'items': [ticket]
            });
    expect(find.text('Respuesta QA'), findsOneWidget);
    expect(find.text('Calificar atención'), findsNothing);
    ticket.addAll({
      'reply': null,
      'resolved_at': '2026-11-22T10:00:00Z',
      'can_rate': true
    });
    await t.ensureVisible(find.text('Actualizar mis tickets'));
    await t.tap(find.text('Actualizar mis tickets'));
    await t.pumpAndSettle();
    expect(find.text('Ticket #1482'), findsOneWidget);
    expect(find.text('Resuelto'), findsOneWidget);
    expect(find.text('Calificar atención'), findsOneWidget);
  });

  testWidgets(
      'category persists, reply offers one survey and rating becomes read-only',
      (t) async {
    final tickets = <Map<String, dynamic>>[
      {
        'id': 'pending',
        'subject': 'Ticket A',
        'message': 'Prueba A',
        'category': 'other',
        'reply': null,
        'rating': null
      },
      {
        'id': 'answered',
        'subject': 'Ticket B',
        'message': 'Prueba B',
        'category': 'wearable_sync',
        'reply': 'Respuesta de prueba',
        'rating': null
      }
    ];
    Map? submitted;
    final ratings = <int>[];
    await mount(t, const SupportScreen(), (request) {
      if (request.method == 'POST') {
        submitted = request.data as Map;
        return {'id': 'new'};
      }
      if (request.method == 'PUT') {
        expect(request.path, '/support/tickets/answered/rating');
        final value = request.data['rating'] as int;
        ratings.add(value);
        tickets.last['rating'] = value;
        return {'rating': value};
      }
      return {'items': tickets};
    });
    await t.tap(find.byType(DropdownButtonFormField<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('Cobros y planes').last);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).at(0), 'Asunto QA');
    await t.enterText(find.byType(TextFormField).at(1), 'Mensaje QA');
    await t.ensureVisible(find.text('Enviar ticket'));
    await t.tap(find.text('Enviar ticket'));
    await t.pumpAndSettle();
    expect(submitted?['category'], 'billing_plans');
    expect(find.byType(SnackBar), findsNothing);
    await t.drag(find.byType(ListView), const Offset(0, -900));
    await t.pumpAndSettle();
    expect(find.text('Pendiente'), findsOneWidget);
    expect(find.text('Respondido'), findsOneWidget);
    expect(find.text('Respuesta de prueba'), findsOneWidget);
    expect(find.text('Sincronización del reloj o pulsera'), findsWidgets);
    final survey = find.byType(DropdownButton<int>);
    await t.ensureVisible(survey);
    await t.pumpAndSettle();
    await t.tap(survey);
    await t.pumpAndSettle();
    await t.tap(find.text('4 de 5').last);
    await t.pumpAndSettle();
    expect(ratings, [4]);
    expect(find.text('Tu calificación: 4 de 5'), findsOneWidget);
    expect(find.text('Calificar atención'), findsNothing);
  });

  for (final type in ['caregiver_profile', 'message']) {
    testWidgets(
        'report sheet validates and submits only reference and reason for $type',
        (t) async {
      final requests = <RequestOptions>[];
      await mount(
          t,
          Scaffold(
              body: ReportAction(contentType: type, contentRef: 'fixture-id')),
          (r) {
        requests.add(r);
        return {'id': 'report'};
      });
      await t.tap(find.text('Reportar'));
      await t.pumpAndSettle();
      await t.tap(find.text('Enviar reporte'));
      await t.pump();
      expect(find.text('Escribe el motivo del reporte.'), findsOneWidget);
      expect(requests, isEmpty);
      await t.enterText(find.byType(TextField), '  Motivo ficticio  ');
      await t.tap(find.text('Enviar reporte'));
      await t.pumpAndSettle();
      expect(requests.single.path, '/moderation/reports');
      expect(requests.single.data, {
        'content_type': type,
        'content_ref': 'fixture-id',
        'reason': 'Motivo ficticio'
      });
      expect(find.text('Recibimos tu reporte.'), findsOneWidget);
    });
  }
}
