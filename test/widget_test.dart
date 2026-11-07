import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agecare_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:agecare_app/features/auth/presentation/screens/register_screen.dart';

void main() {
  testWidgets('El registro rechaza campos obligatorios vacíos', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWith(
            (ref) => throw StateError(
              'Un formulario inválido no debe consultar la API',
            ),
          ),
        ],
        child: const MaterialApp(
          home: RegisterScreen(),
        ),
      ),
    );

    await tester.pumpAndSettle();

    final button = find.widgetWithText(ElevatedButton, 'Crear cuenta');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.text('Escribe tu nombre completo'), findsOneWidget);
    expect(find.text('Ingresa un correo válido'), findsOneWidget);
    expect(find.text('Mínimo 8 caracteres'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
