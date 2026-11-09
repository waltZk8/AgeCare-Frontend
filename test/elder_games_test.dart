import 'package:agecare_app/features/patients/presentation/screens/elder_games.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('los juegos web abren pantallas dedicadas y tienen acciones',
      (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: ElderGames())));
    await t.tap(find.text('Conecta los puntos'));
    await t.pumpAndSettle();
    await t.tap(find.text('4'));
    await t.pumpAndSettle();
    expect(find.text('Vamos con calma. Busca el 1.'), findsOneWidget);
    for (var i = 1; i <= 5; i++) {
      await t.tap(find.text('$i'));
      await t.pumpAndSettle();
    }
    expect(find.text('¡Figura completa!'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Rompecabezas'));
    await t.pumpAndSettle();
    await t.tap(find.text('3 × 3'));
    await t.pumpAndSettle();
    expect(find.byType(GridView), findsOneWidget);
    await t.tap(find.text('Ver paisaje de ayuda'));
    await t.pumpAndSettle();
    expect(find.byType(GridView), findsNothing);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Encuentra las diferencias'));
    await t.pumpAndSettle();
    final hint = find.text('Dame una pista');
    await t.ensureVisible(hint);
    await t.tap(hint);
    await t.pumpAndSettle();
    expect(find.text('Pista: revisa sol.'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
