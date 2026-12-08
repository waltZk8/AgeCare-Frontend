import 'dart:async';

import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/patients/data/circle_repository.dart';
import 'package:agecare_app/features/patients/presentation/screens/invitation_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const _token = 'abcdefghijklmnopqrstuvwxyz0123456789_-ABCDEF';

const _user = SessionUser(
  id: 'u1',
  fullName: 'Cuenta Ficticia',
  email: 'cuenta@example.invalid',
  profile: RoleType.elder,
  emailVerified: true,
);

class _Session extends SessionController {
  @override
  Future<SessionUser?> build() async => _user;
}

class _FakeCircle extends CircleRepository {
  _FakeCircle() : super(ApiClient());

  final previews = <String>[];
  final accepts = <(String, String)>[];
  String role = 'caregiver';
  Object? previewError;
  Object? acceptError;
  Completer<void>? gate;

  @override
  Future<Map<String, dynamic>> preview(String token) async {
    previews.add(token);
    await gate?.future;
    if (previewError != null) throw previewError!;
    return {
      'patient_id': 'p-9',
      'patient_name': 'Persona Ficticia',
      'responsible_name': 'Responsable Ficticio',
      'account_email': 'destino@example.invalid',
      'role': role,
    };
  }

  @override
  Future<void> accept(String token, String patientId) async {
    accepts.add((token, patientId));
    if (acceptError != null) throw acceptError!;
  }
}

Future<void> _mount(WidgetTester tester, _FakeCircle repo) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 1600);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, __) => const InvitationScreen()),
    GoRoute(
        path: '/shell',
        builder: (_, __) => const Scaffold(body: Text('Círculo QA'))),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      circleRepositoryProvider.overrideWithValue(repo),
      sessionProvider.overrideWith(_Session.new),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
}

Future<void> _revisar(WidgetTester tester, String code) async {
  await tester.enterText(find.byKey(const Key('invitation-input')), code);
  await tester.pump();
  await tester.tap(find.byKey(const Key('invitation-preview')));
  await tester.pumpAndSettle();
}

ElevatedButton _accept(WidgetTester tester) =>
    tester.widget<ElevatedButton>(find.byKey(const Key('invitation-accept')));

void main() {
  testWidgets('al inicio solo ofrece revisar y no muestra vista previa',
      (tester) async {
    await _mount(tester, _FakeCircle());
    expect(find.text('Aceptar invitación'), findsOneWidget);
    expect(find.byKey(const Key('invitation-accept')), findsNothing);
    expect(find.textContaining('Persona:'), findsNothing);
  });

  testWidgets('un código mal formado se explica y no consulta al servidor',
      (tester) async {
    final repo = _FakeCircle();
    await _mount(tester, repo);
    await _revisar(tester, 'corto');
    expect(find.text('Pega el código de invitación completo que recibiste.'),
        findsOneWidget);
    expect(repo.previews, isEmpty);
  });

  testWidgets('vista previa muestra persona, responsable, cuenta y perfil',
      (tester) async {
    final repo = _FakeCircle();
    await _mount(tester, repo);
    await _revisar(tester, '  $_token  ');
    expect(repo.previews, [_token]);
    expect(find.text('Persona: Persona Ficticia'), findsOneWidget);
    expect(find.text('Responsable: Responsable Ficticio'), findsOneWidget);
    expect(find.text('Cuenta: destino@example.invalid'), findsOneWidget);
    expect(find.text('Perfil: Cuidador'), findsOneWidget);
    // Perfil no elder: no pide confirmar la ficha.
    expect(find.byKey(const Key('invitation-confirm-person')), findsNothing);
    expect(_accept(tester).onPressed, isNotNull);
  });

  testWidgets('el código numérico de 12 dígitos se normaliza', (tester) async {
    final repo = _FakeCircle();
    await _mount(tester, repo);
    await _revisar(tester, '0123 4567-8901');
    expect(repo.previews, ['012345678901']);
  });

  testWidgets(
      'aceptar envía el código con la ficha esperada y entra al círculo',
      (tester) async {
    final repo = _FakeCircle();
    await _mount(tester, repo);
    await _revisar(tester, _token);
    await tester.tap(find.byKey(const Key('invitation-accept')));
    await tester.pumpAndSettle();
    expect(repo.accepts, [(_token, 'p-9')]);
    expect(find.text('Círculo QA'), findsOneWidget);
  });

  testWidgets('editar el código descarta la vista previa anterior',
      (tester) async {
    final repo = _FakeCircle();
    await _mount(tester, repo);
    await _revisar(tester, _token);
    expect(find.text('Persona: Persona Ficticia'), findsOneWidget);
    await tester.enterText(
        find.byKey(const Key('invitation-input')), '${_token}X');
    await tester.pump();
    expect(find.text('Persona: Persona Ficticia'), findsNothing);
    expect(find.byKey(const Key('invitation-accept')), findsNothing);
  });

  testWidgets(
      'invitación de adulto mayor exige confirmar que la ficha corresponde',
      (tester) async {
    final repo = _FakeCircle()..role = 'elder';
    await _mount(tester, repo);
    await _revisar(tester, _token);
    expect(find.text('Perfil: Adulto mayor'), findsOneWidget);
    expect(find.text('Nombre de tu cuenta: Cuenta Ficticia'), findsOneWidget);
    expect(find.text('Esta ficha me corresponde'), findsOneWidget);
    expect(_accept(tester).onPressed, isNull);
    // Sin confirmar, tocar el botón no acepta nada.
    await tester.tap(find.byKey(const Key('invitation-accept')),
        warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(repo.accepts, isEmpty);

    await tester.tap(find.byKey(const Key('invitation-confirm-person')));
    await tester.pump();
    expect(_accept(tester).onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('invitation-accept')));
    await tester.pumpAndSettle();
    expect(repo.accepts, [(_token, 'p-9')]);
  });

  testWidgets('desmarcar la confirmación vuelve a bloquear la aceptación',
      (tester) async {
    final repo = _FakeCircle()..role = 'elder';
    await _mount(tester, repo);
    await _revisar(tester, _token);
    await tester.tap(find.byKey(const Key('invitation-confirm-person')));
    await tester.pump();
    expect(_accept(tester).onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('invitation-confirm-person')));
    await tester.pump();
    expect(_accept(tester).onPressed, isNull);
  });

  testWidgets('un error de la API al revisar muestra su mensaje',
      (tester) async {
    final repo = _FakeCircle()
      ..previewError = const ApiException(
          statusCode: 404,
          code: 'NOT_FOUND',
          message: 'La invitación venció o no existe.');
    await _mount(tester, repo);
    await _revisar(tester, _token);
    expect(find.text('La invitación venció o no existe.'), findsOneWidget);
    expect(find.byKey(const Key('invitation-accept')), findsNothing);
  });

  testWidgets('un error desconocido al revisar usa el mensaje genérico',
      (tester) async {
    final repo = _FakeCircle()..previewError = StateError('raro');
    await _mount(tester, repo);
    await _revisar(tester, _token);
    expect(find.text('No pudimos comprobar la invitación. Intenta nuevamente.'),
        findsOneWidget);
  });

  testWidgets('si aceptar falla se muestra el error y se pide revisar de nuevo',
      (tester) async {
    final repo = _FakeCircle()
      ..acceptError = const ApiException(
          statusCode: 409,
          code: 'USED',
          message: 'Esta invitación ya fue usada.');
    await _mount(tester, repo);
    await _revisar(tester, _token);
    await tester.tap(find.byKey(const Key('invitation-accept')));
    await tester.pumpAndSettle();
    expect(find.text('Esta invitación ya fue usada.'), findsOneWidget);
    expect(find.text('Persona: Persona Ficticia'), findsNothing);
    expect(find.text('Círculo QA'), findsNothing);
  });

  testWidgets('mientras revisa bloquea el campo y el botón', (tester) async {
    final repo = _FakeCircle()..gate = Completer<void>();
    await _mount(tester, repo);
    await tester.enterText(find.byKey(const Key('invitation-input')), _token);
    await tester.tap(find.byKey(const Key('invitation-preview')));
    await tester.pump();
    expect(
        tester
            .widget<ElevatedButton>(find.byKey(const Key('invitation-preview')))
            .onPressed,
        isNull);
    expect(
        tester
            .widget<TextField>(find.byKey(const Key('invitation-input')))
            .enabled,
        isFalse);
    repo.gate!.complete();
    await tester.pumpAndSettle();
    expect(repo.previews, hasLength(1));
    expect(find.text('Persona: Persona Ficticia'), findsOneWidget);
  });
}
