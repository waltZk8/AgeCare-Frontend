import 'dart:async';

import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/features/patients/data/circle_repository.dart';
import 'package:agecare_app/features/patients/domain/patient_model.dart';
import 'package:agecare_app/features/patients/presentation/providers/patients_providers.dart';
import 'package:agecare_app/features/patients/presentation/screens/circle_overview.dart';
import 'package:agecare_app/features/patients/presentation/screens/invitation_screen.dart';
import 'package:agecare_app/features/patients/presentation/screens/patient_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Repositorio de círculo sustituido: registra las invitaciones y permite
/// controlar su resultado sin tocar la red.
class _FakeCircle extends CircleRepository {
  _FakeCircle() : super(ApiClient());

  final sent = <(String, String, RoleType)>[];
  Map<String, dynamic> reply = {'delivery_status': 'sent'};
  Object? error;
  Completer<void>? gate;

  @override
  Future<Map<String, dynamic>> invite(
      String patientId, String email, RoleType role) async {
    sent.add((patientId, email, role));
    await gate?.future;
    if (error != null) throw error!;
    return reply;
  }
}

const _overview = {
  'date': '2026-11-24',
  'agenda_available': false,
  'activities': [],
  'doses': [],
  'next_control': null,
};

PatientModel _patient({
  List<String> conditions = const ['Hipertensión ficticia'],
  String? notes = 'Nota ficticia',
  DateTime? birthDate,
}) =>
    PatientModel(
      id: 'p1',
      fullName: 'Elena Ficticia',
      birthDate: birthDate,
      conditions: conditions,
      notes: notes,
    );

Future<_FakeCircle> _mount(
  WidgetTester tester, {
  Future<PatientModel> Function()? patient,
  bool owner = false,
  bool embedded = false,
  ValueChanged<bool>? onDraft,
  _FakeCircle? repo,
  GoRouter? router,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 2600);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final circle = repo ?? _FakeCircle();
  final screen = PatientDetailScreen(
      patientId: 'p1', embedded: embedded, onDraftChanged: onDraft);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      circleRepositoryProvider.overrideWithValue(circle),
      patientDetailProvider('p1').overrideWith(
          (_) => patient == null ? Future.value(_patient()) : patient()),
      myPatientsProvider.overrideWith((_) async => [
            PatientModel(
                id: 'p1',
                fullName: 'Elena Ficticia',
                birthDate: null,
                role: RoleType.family,
                isOwner: owner),
          ]),
      circleOverviewProvider('p1').overrideWith((_) async => _overview),
    ],
    child: router == null
        ? MaterialApp(home: embedded ? Scaffold(body: screen) : screen)
        : MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return circle;
}

void main() {
  testWidgets('muestra nombre, edad, padecimientos, notas y el resumen',
      (tester) async {
    final year = DateTime.now().year - 80;
    await _mount(tester,
        patient: () async => _patient(birthDate: DateTime(year, 1, 1)));
    expect(find.text('Ficha de cuidado'), findsOneWidget);
    expect(find.text('Elena Ficticia'), findsOneWidget);
    expect(find.text('80 años'), findsOneWidget);
    expect(find.text('Hipertensión ficticia'), findsOneWidget);
    expect(find.text('Nota ficticia'), findsOneWidget);
    expect(find.byType(CircleOverview), findsOneWidget);
    expect(find.textContaining('Tu círculo hoy'), findsOneWidget);
  });

  testWidgets('sin datos clínicos usa textos vacíos y no muestra edad',
      (tester) async {
    await _mount(tester,
        patient: () async => _patient(conditions: const [], notes: ''));
    expect(find.text('Sin registros'), findsOneWidget);
    expect(find.text('Sin notas'), findsOneWidget);
    expect(find.textContaining(' años'), findsNothing);
  });

  testWidgets('varios padecimientos se unen con comas', (tester) async {
    await _mount(tester,
        patient: () async => _patient(conditions: const ['Uno', 'Dos']));
    expect(find.text('Uno, Dos'), findsOneWidget);
  });

  testWidgets('quien no es titular no ve el formulario de invitación',
      (tester) async {
    await _mount(tester, owner: false);
    expect(find.text('Invitar a tu círculo'), findsNothing);
    expect(find.text('Enviar invitación'), findsNothing);
  });

  testWidgets('modo incrustado no agrega barra de título', (tester) async {
    await _mount(tester, embedded: true);
    expect(find.byType(AppBar), findsNothing);
    expect(find.text('Elena Ficticia'), findsOneWidget);
  });

  testWidgets('mientras carga muestra un indicador de progreso',
      (tester) async {
    final gate = Completer<PatientModel>();
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        circleRepositoryProvider.overrideWithValue(_FakeCircle()),
        patientDetailProvider('p1').overrideWith((_) => gate.future),
        myPatientsProvider.overrideWith((_) async => const []),
      ],
      child: const MaterialApp(home: PatientDetailScreen(patientId: 'p1')),
    ));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Elena Ficticia'), findsNothing);
    gate.complete(_patient());
    await tester.pumpAndSettle();
    expect(find.text('Elena Ficticia'), findsOneWidget);
  });

  testWidgets('un error de la API muestra su mensaje y vuelve al inicio',
      (tester) async {
    final router = GoRouter(routes: [
      GoRoute(
          path: '/',
          builder: (_, __) => const PatientDetailScreen(patientId: 'p1')),
      GoRoute(
          path: '/shell',
          builder: (_, __) => const Scaffold(body: Text('Inicio QA'))),
    ]);
    addTearDown(router.dispose);
    await _mount(tester,
        router: router,
        patient: () async => throw const ApiException(
            statusCode: 403,
            code: 'FORBIDDEN',
            message: 'No tienes acceso a esta ficha.'));
    expect(find.text('No tienes acceso a esta ficha.'), findsOneWidget);
    await tester.tap(find.text('Volver y actualizar círculos'));
    await tester.pumpAndSettle();
    expect(find.text('Inicio QA'), findsOneWidget);
  });

  testWidgets('un error desconocido usa el mensaje genérico', (tester) async {
    await _mount(tester, patient: () async => throw StateError('interno'));
    expect(find.text('No pudimos consultar la ficha.'), findsOneWidget);
    expect(find.textContaining('interno'), findsNothing);
  });

  group('titular invita', () {
    Future<void> escribir(WidgetTester tester, String email) async {
      await tester.enterText(
          find.widgetWithText(TextField, 'Correo de la persona invitada'),
          email);
      await tester.pump();
    }

    Future<void> enviar(WidgetTester tester) async {
      await tester.tap(find.text('Enviar invitación'));
      await tester.pumpAndSettle();
    }

    testWidgets('rechaza un correo inválido sin llamar al servidor',
        (tester) async {
      final repo = await _mount(tester, owner: true);
      expect(find.text('Invitar a tu círculo'), findsOneWidget);
      await escribir(tester, 'sin-arroba');
      await enviar(tester);
      expect(find.text('Ingresa un correo válido.'), findsOneWidget);
      expect(repo.sent, isEmpty);
    });

    testWidgets('envío aceptado: limpia el campo y avisa que falta comprobar',
        (tester) async {
      final drafts = <bool>[];
      final repo = await _mount(tester, owner: true, onDraft: drafts.add);
      await escribir(tester, 'persona@example.invalid');
      expect(drafts.last, isTrue);
      await enviar(tester);
      expect(repo.sent.single,
          ('p1', 'persona@example.invalid', RoleType.caregiver));
      expect(find.textContaining('Se aceptó el envío de la invitación'),
          findsOneWidget);
      expect(
          tester
              .widget<TextField>(find.widgetWithText(
                  TextField, 'Correo de la persona invitada'))
              .controller!
              .text,
          isEmpty);
      expect(drafts.last, isFalse);
    });

    testWidgets('envío sin confirmar advierte antes de reenviar',
        (tester) async {
      final repo = _FakeCircle()..reply = {'delivery_status': 'unknown'};
      await _mount(tester, owner: true, repo: repo);
      await escribir(tester, 'persona@example.invalid');
      await enviar(tester);
      expect(find.textContaining('el envío por correo no está confirmado'),
          findsOneWidget);
    });

    testWidgets('cambiar el perfil marca borrador y se envía con ese perfil',
        (tester) async {
      final drafts = <bool>[];
      final repo = await _mount(tester, owner: true, onDraft: drafts.add);
      await tester.tap(find.byType(DropdownButtonFormField<RoleType>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Médico').last);
      await tester.pumpAndSettle();
      expect(drafts, [true]);
      await escribir(tester, 'doc@example.invalid');
      await enviar(tester);
      expect(repo.sent.single.$3, RoleType.doctor);
    });

    testWidgets('borrar el correo con el perfil por defecto no es borrador',
        (tester) async {
      final drafts = <bool>[];
      await _mount(tester, owner: true, onDraft: drafts.add);
      await escribir(tester, 'a@b.co');
      await escribir(tester, '');
      expect(drafts, [true, false]);
    });

    testWidgets('error de la API muestra su mensaje', (tester) async {
      final repo = _FakeCircle()
        ..error = const ApiException(
            statusCode: 409,
            code: 'DUPLICATE',
            message: 'Esa persona ya pertenece al círculo.');
      await _mount(tester, owner: true, repo: repo);
      await escribir(tester, 'persona@example.invalid');
      await enviar(tester);
      expect(find.text('Esa persona ya pertenece al círculo.'), findsOneWidget);
      // El correo se conserva para poder corregirlo.
      expect(find.text('persona@example.invalid'), findsOneWidget);
    });

    testWidgets('error desconocido pide actualizar antes de repetir',
        (tester) async {
      final repo = _FakeCircle()..error = StateError('raro');
      await _mount(tester, owner: true, repo: repo);
      await escribir(tester, 'persona@example.invalid');
      await enviar(tester);
      expect(find.textContaining('Actualiza antes de repetir'), findsOneWidget);
    });

    testWidgets('mientras envía bloquea el botón y evita un segundo envío',
        (tester) async {
      final repo = _FakeCircle()..gate = Completer<void>();
      await _mount(tester, owner: true, repo: repo);
      await escribir(tester, 'persona@example.invalid');
      await tester.tap(find.text('Enviar invitación'));
      await tester.pump();
      final button = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'Enviar invitación'));
      expect(button.onPressed, isNull);
      expect(
          tester
              .widget<TextField>(find.widgetWithText(
                  TextField, 'Correo de la persona invitada'))
              .enabled,
          isFalse);
      expect(repo.sent, hasLength(1));
      repo.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('Se aceptó el envío'), findsOneWidget);
      expect(repo.sent, hasLength(1));
    });
  });
}
