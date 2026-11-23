import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/auth/presentation/screens/password_recovery_screen.dart';

void main() {
  Future<void> mount(WidgetTester t, RecoveryCall call) async {
    await t.pumpWidget(ProviderScope(
        overrides: [recoveryCallProvider.overrideWithValue(call)],
        child: const MaterialApp(home: PasswordRecoveryScreen())));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets('correo inválido no consulta y aceptación no revela si existe',
      (t) async {
    var calls = 0;
    await mount(t, (path, data, cancel) async {
      calls++;
      expect(path, 'recovery');
    });
    await tap(t, find.byKey(const Key('recovery-request')));
    expect(calls, 0);
    await t.enterText(
        find.byKey(const Key('recovery-email')), 'ficticia@example.com');
    await tap(t, find.byKey(const Key('recovery-request')));
    expect(calls, 1);
    expect(
        find.textContaining('Si el correo tiene una cuenta'), findsOneWidget);
    expect(find.byKey(const Key('recovery-token')), findsOneWidget);
  });
  testWidgets(
      'restablecimiento valida confirmación y borra credenciales al terminar',
      (t) async {
    var calls = 0;
    await mount(t, (path, data, cancel) async {
      calls++;
      expect(path, 'reset');
      expect(data['new_password'], 'NewPass123!');
    });
    await tap(t, find.text('Ya tengo un código'));
    await tap(t, find.byKey(const Key('recovery-reset')));
    expect(calls, 0);
    await t.enterText(find.byKey(const Key('recovery-token')), 'x' * 43);
    await t.enterText(
        find.byKey(const Key('recovery-password')), 'NewPass123!');
    await t.enterText(find.byKey(const Key('recovery-confirm')), 'Other123!');
    await tap(t, find.byKey(const Key('recovery-reset')));
    expect(calls, 0);
    expect(find.text('Las contraseñas no coinciden'), findsOneWidget);
    await t.enterText(find.byKey(const Key('recovery-confirm')), 'NewPass123!');
    await tap(t, find.byKey(const Key('recovery-reset')));
    expect(calls, 1);
    expect(find.byKey(const Key('recovery-password')), findsNothing);
    expect(find.textContaining('Contraseña actualizada'), findsOneWidget);
  });
  testWidgets('doble envío bloqueado y respuesta después de salir descartada',
      (t) async {
    final done = Completer<void>();
    var calls = 0;
    await mount(t, (path, data, cancel) {
      calls++;
      return done.future;
    });
    await t.enterText(
        find.byKey(const Key('recovery-email')), 'ficticia@example.com');
    await t.ensureVisible(find.byKey(const Key('recovery-request')));
    await t.tap(find.byKey(const Key('recovery-request')));
    await t.pump();
    expect(
        t
            .widget<ElevatedButton>(find.byKey(const Key('recovery-request')))
            .onPressed,
        isNull);
    await t.pumpWidget(const SizedBox.shrink());
    done.complete();
    await t.pumpAndSettle();
    expect(calls, 1);
    expect(t.takeException(), isNull);
  });
}
