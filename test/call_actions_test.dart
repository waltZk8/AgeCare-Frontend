import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/notifications/call_actions.dart';

void main() {
  testWidgets('L4 solo abre tel al tocar, cuidadora y Chile 133 por defecto',
      (t) async {
    final dialed = <Uri>[];
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          caregiverContactsProvider.overrideWithValue((p, c) async => [
                {'name': 'QA', 'phone': '+56 912345678'}
              ]),
          dialNumberProvider.overrideWithValue((u) async {
            dialed.add(u);
            return true;
          })
        ],
        child: const MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(child: CallActions(patient: 'p'))),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(dialed, isEmpty);
    await t.tap(find.text('Llamar a emergencias'));
    await t.pumpAndSettle();
    expect(dialed.single.toString(), 'tel:133');
    await t.tap(find.text('Llamar a la cuidadora: QA'));
    await t.pumpAndSettle();
    expect(dialed.last.scheme, 'tel');
    expect(dialed.last.path, '+56912345678');
  });
  testWidgets('L4 fallo del lanzador muestra número manual y no llama solo',
      (t) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [dialNumberProvider.overrideWithValue((_) async => false)],
        child: const MaterialApp(home: Scaffold(body: CallActions())),
      ),
    );
    await t.tap(find.text('Llamar a emergencias'));
    await t.pumpAndSettle();
    expect(find.textContaining('Marca 133 manualmente'), findsOneWidget);
    expect(emergencyNumbers('CL').keys, ['133', '131', '132']);
    expect(emergencyNumbers('XX', custom: ''), isEmpty);
  });
}
