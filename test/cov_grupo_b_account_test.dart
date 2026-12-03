import 'dart:async';

import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/core/storage/token_storage.dart';
import 'package:agecare_app/features/auth/data/auth_repository.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/auth/presentation/screens/account_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const _pending = SessionUser(
  id: 'u1',
  fullName: 'Cuenta Ficticia',
  email: 'cuenta@example.invalid',
  profile: RoleType.family,
  emailVerified: false,
);
const _verified = SessionUser(
  id: 'u1',
  fullName: 'Cuenta Ficticia',
  email: 'cuenta@example.invalid',
  profile: RoleType.family,
  emailVerified: true,
);
const _assisted = SessionUser(
  id: 'e1',
  fullName: 'Elena Ficticia',
  email: 'fixture@assisted.agecare.invalid',
  profile: RoleType.elder,
  emailVerified: false,
);

class _Session extends SessionController {
  _Session(this.initial, {this.afterReload, this.gate});
  final SessionUser? initial;
  final SessionUser? afterReload;
  final Completer<SessionUser?>? gate;
  int reloads = 0;
  int logouts = 0;
  Object? logoutError;

  @override
  Future<SessionUser?> build() async => gate != null ? gate!.future : initial;

  @override
  Future<void> reloadAccount() async {
    reloads++;
    state = AsyncData(afterReload ?? initial);
  }

  @override
  Future<void> logout() async {
    logouts++;
    if (logoutError != null) throw logoutError!;
  }
}

class _FakeAuth extends AuthRepository {
  _FakeAuth() : super(apiClient: ApiClient(), tokenStorage: TokenStorage());

  final verified = <String>[];
  String confirmedUser = 'u1';
  String resend = 'sent';
  Object? verifyError;
  Completer<void>? resendGate;
  int resends = 0;

  @override
  Future<String> verifyEmail(String token) async {
    verified.add(token);
    if (verifyError != null) throw verifyError!;
    return confirmedUser;
  }

  @override
  Future<String> resendConfirmation() async {
    resends++;
    await resendGate?.future;
    return resend;
  }
}

late _Session _session;

Future<_FakeAuth> _mount(
  WidgetTester tester,
  SessionUser? user, {
  SessionUser? afterReload,
  _FakeAuth? auth,
  Completer<SessionUser?>? gate,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 1600);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final repo = auth ?? _FakeAuth();
  _session = _Session(user, afterReload: afterReload, gate: gate);
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, __) => const AccountScreen()),
    GoRoute(
        path: '/shell',
        builder: (_, __) => const Scaffold(body: Text('Círculo QA'))),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authRepositoryProvider.overrideWithValue(repo),
      sessionProvider.overrideWith(() => _session),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  // El indicador de progreso nunca se estabiliza: basta un cuadro.
  if (gate != null) {
    await tester.pump();
  } else {
    await tester.pumpAndSettle();
  }
  return repo;
}

Future<void> _tapText(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

Finder get _message => find.byKey(const Key('account-message'));

void main() {
  testWidgets('mientras la sesión carga solo hay un indicador de progreso',
      (tester) async {
    final gate = Completer<SessionUser?>();
    await _mount(tester, null, gate: gate);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Mi cuenta'), findsNothing);
    gate.complete(_verified);
    await tester.pumpAndSettle();
    expect(find.text('Mi cuenta'), findsOneWidget);
  });

  testWidgets('cuenta confirmada muestra sus datos y lleva al círculo',
      (tester) async {
    await _mount(tester, _verified);
    expect(find.text('Cuenta Ficticia'), findsOneWidget);
    expect(find.text('cuenta@example.invalid'), findsOneWidget);
    expect(find.text('Perfil: Familiar'), findsOneWidget);
    expect(find.text('Correo confirmado'), findsOneWidget);
    expect(find.byKey(const Key('confirmation-code')), findsNothing);
    await _tapText(tester, 'Ir a mi círculo');
    expect(find.text('Círculo QA'), findsOneWidget);
  });

  testWidgets('cuenta asistida oculta el correo sintético y ofrece el círculo',
      (tester) async {
    await _mount(tester, _assisted);
    expect(find.text('Perfil: Adulto mayor'), findsOneWidget);
    expect(find.text(_assisted.email), findsNothing);
    expect(find.text('Entras a AgeCare con un código de tu familia.'),
        findsOneWidget);
    expect(find.byKey(const Key('confirmation-code')), findsNothing);
    await _tapText(tester, 'Ir a mi círculo');
    expect(find.text('Círculo QA'), findsOneWidget);
  });

  group('correo sin confirmar', () {
    testWidgets('muestra el formulario de confirmación', (tester) async {
      await _mount(tester, _pending);
      expect(find.text('Confirma tu correo para continuar'), findsOneWidget);
      expect(find.byKey(const Key('confirmation-code')), findsOneWidget);
      expect(find.text('Ir a mi círculo'), findsNothing);
      expect(_message, findsNothing);
    });

    testWidgets('un código mal formado se explica y no se envía',
        (tester) async {
      final auth = await _mount(tester, _pending);
      await tester.enterText(
          find.byKey(const Key('confirmation-code')), 'abc');
      await tester.tap(find.byKey(const Key('account-verify-email')));
      await tester.pumpAndSettle();
      expect(
          tester.widget<Text>(_message).data,
          'Pega el código de confirmación completo que recibiste por correo.');
      expect(auth.verified, isEmpty);
      expect(_session.reloads, 0);
    });

    testWidgets('código correcto confirma, recarga la cuenta y limpia el campo',
        (tester) async {
      final auth = await _mount(tester, _pending, afterReload: _verified);
      await tester.enterText(
          find.byKey(const Key('confirmation-code')), '0123 4567 8901');
      await tester.tap(find.byKey(const Key('account-verify-email')));
      await tester.pumpAndSettle();
      expect(auth.verified, ['012345678901']);
      expect(_session.reloads, 1);
      expect(tester.widget<Text>(_message).data, 'Tu correo está confirmado.');
      // La cuenta ya quedó confirmada: el formulario desaparece.
      expect(find.byKey(const Key('confirmation-code')), findsNothing);
      expect(find.text('Correo confirmado'), findsOneWidget);
    });

    testWidgets('un código de otra cuenta no recarga ni confirma',
        (tester) async {
      final auth = _FakeAuth()..confirmedUser = 'otra-cuenta';
      await _mount(tester, _pending, auth: auth);
      await tester.enterText(
          find.byKey(const Key('confirmation-code')), '012345678901');
      await tester.tap(find.byKey(const Key('account-verify-email')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(_message).data,
          contains('corresponde a otra cuenta'));
      expect(_session.reloads, 0);
      expect(find.byKey(const Key('confirmation-code')), findsOneWidget);
      expect(
          tester
              .widget<TextField>(find.byKey(const Key('confirmation-code')))
              .controller!
              .text,
          '012345678901');
    });

    testWidgets('un error de la API al confirmar muestra su mensaje',
        (tester) async {
      final auth = _FakeAuth()
        ..verifyError = const ApiException(
            statusCode: 400, code: 'EXPIRED', message: 'El código venció.');
      await _mount(tester, _pending, auth: auth);
      await tester.enterText(
          find.byKey(const Key('confirmation-code')), '012345678901');
      await tester.tap(find.byKey(const Key('account-verify-email')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(_message).data, 'El código venció.');
    });

    testWidgets('un error desconocido al confirmar usa el mensaje genérico',
        (tester) async {
      final auth = _FakeAuth()..verifyError = StateError('raro');
      await _mount(tester, _pending, auth: auth);
      await tester.enterText(
          find.byKey(const Key('confirmation-code')), '012345678901');
      await tester.tap(find.byKey(const Key('account-verify-email')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(_message).data,
          'No pudimos completar la acción. Vuelve a intentarlo.');
    });

    testWidgets('"Ya confirmé mi correo" dice si todavía falta',
        (tester) async {
      await _mount(tester, _pending, afterReload: _pending);
      await tester.tap(find.byKey(const Key('account-check-email')));
      await tester.pumpAndSettle();
      expect(_session.reloads, 1);
      expect(tester.widget<Text>(_message).data,
          'Tu correo todavía no está confirmado.');
      expect(find.byKey(const Key('confirmation-code')), findsOneWidget);
    });

    testWidgets('"Ya confirmé mi correo" detecta la confirmación',
        (tester) async {
      await _mount(tester, _pending, afterReload: _verified);
      await tester.tap(find.byKey(const Key('account-check-email')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(_message).data, 'Tu correo está confirmado.');
      expect(find.text('Correo confirmado'), findsOneWidget);
    });

    for (final (status, expected) in [
      ('sent', 'Se aceptó el envío. Revisa tu bandeja y spam.'),
      ('verified', 'Este correo ya está confirmado. Comprueba el estado.'),
      ('recently_sent',
          'Ya se solicitó un mensaje recientemente. Revisa tu bandeja.'),
      ('cooldown',
          'Ya se solicitó un mensaje recientemente. Revisa tu bandeja.'),
      ('otro', 'El envío no está confirmado. Espera y vuelve a intentarlo.'),
    ]) {
      testWidgets('reenviar con estado "$status" explica el resultado',
          (tester) async {
        final auth = _FakeAuth()..resend = status;
        await _mount(tester, _pending, auth: auth);
        await _tapText(tester, 'Reenviar confirmación');
        expect(auth.resends, 1);
        expect(tester.widget<Text>(_message).data, expected);
      });
    }

    testWidgets('mientras reenvía bloquea los botones y evita duplicados',
        (tester) async {
      final auth = _FakeAuth()..resendGate = Completer<void>();
      await _mount(tester, _pending, auth: auth);
      await tester.tap(find.text('Reenviar confirmación'));
      await tester.pump();
      for (final key in ['account-verify-email', 'account-check-email', 'logout']) {
        expect(
            tester
                .widget<ButtonStyleButton>(find.byKey(Key(key)))
                .onPressed,
            isNull,
            reason: key);
      }
      expect(
          tester
              .widget<TextField>(find.byKey(const Key('confirmation-code')))
              .enabled,
          isFalse);
      auth.resendGate!.complete();
      await tester.pumpAndSettle();
      expect(auth.resends, 1);
      expect(
          tester
              .widget<ButtonStyleButton>(
                  find.byKey(const Key('account-verify-email')))
              .onPressed,
          isNotNull);
    });
  });

  testWidgets('cerrar sesión la cierra y lo informa', (tester) async {
    await _mount(tester, _verified);
    await tester.tap(find.byKey(const Key('logout')));
    await tester.pumpAndSettle();
    expect(_session.logouts, 1);
    expect(tester.widget<Text>(_message).data, 'Sesión cerrada.');
  });

  testWidgets('si cerrar sesión falla muestra el mensaje genérico',
      (tester) async {
    await _mount(tester, _verified);
    _session.logoutError = StateError('sin red');
    await tester.tap(find.byKey(const Key('logout')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(_message).data,
        'No pudimos completar la acción. Vuelve a intentarlo.');
  });
}
