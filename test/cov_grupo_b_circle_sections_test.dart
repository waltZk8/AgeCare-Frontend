import 'package:agecare_app/features/patients/presentation/screens/circle_sections.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _jokes = [
  '¿Qué le dijo una taza a otra? ¿Qué taza-ciendo?',
  '¿Cómo se despiden los químicos? Ácido un placer.',
  '¿Qué le dijo un semáforo a otro? ¡No me mires, que me estoy cambiando!',
];
const _riddles = [
  ('Cuanto más me quitas, más grande soy. ¿Qué soy?', 'Un agujero.'),
  ('Tengo agujas y no sé coser. ¿Qué soy?', 'Un reloj.'),
  ('Puedo llenar una habitación sin ocupar espacio. ¿Qué soy?', 'La luz.'),
];

Future<void> _size(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 1600);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

void main() {
  group('CaregiverRegister', () {
    testWidgets('cada acción avisa a la pantalla con su borrador o destino',
        (tester) async {
      await _size(tester);
      final events = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: CaregiverRegister(
            onMedication: () => events.add('medicación'),
            onControls: () => events.add('controles'),
            onPhoto: () => events.add('foto'),
            onMessage: (text) => events.add('mensaje:$text'),
          ),
        ),
      ));
      expect(find.text('Registrar'), findsOneWidget);
      expect(
          find.textContaining('Para urgencias, usa los canales de emergencia'),
          findsOneWidget);

      for (final title in [
        'Confirmar medicamento',
        'Nueva observación',
        'Controles de salud',
        'Compartir foto',
        'Informar un incidente',
        'Nota de relevo',
      ]) {
        await tester.tap(find.text(title));
        await tester.pump();
      }
      expect(events, [
        'medicación',
        'mensaje:Observación: ',
        'controles',
        'foto',
        'mensaje:Incidente: ',
        'mensaje:Nota de relevo: ',
      ]);
    });
  });

  group('ElderEntertainment', () {
    Future<void> mount(WidgetTester tester) async {
      await _size(tester);
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: ElderEntertainment()),
      ));
    }

    testWidgets('empieza con chistes y recorre los tres en círculo',
        (tester) async {
      await mount(tester);
      expect(find.text('Entretenimiento'), findsOneWidget);
      expect(find.text(_jokes[0]), findsOneWidget);
      expect(find.text('Ver respuesta'), findsNothing);
      for (final joke in [_jokes[1], _jokes[2], _jokes[0]]) {
        await tester.tap(find.text('Otro chiste'));
        await tester.pump();
        expect(find.text(joke), findsOneWidget);
      }
    });

    testWidgets('las adivinanzas ocultan la respuesta hasta pedirla',
        (tester) async {
      await mount(tester);
      await tester.tap(find.text('Adivinanzas'));
      await tester.pump();
      expect(find.text(_riddles[0].$1), findsOneWidget);
      expect(find.text(_riddles[0].$2), findsNothing);
      await tester.tap(find.text('Ver respuesta'));
      await tester.pump();
      expect(find.text(_riddles[0].$2), findsOneWidget);
      expect(find.text('Ver respuesta'), findsNothing);

      // Al pasar a la siguiente se vuelve a ocultar la respuesta.
      await tester.tap(find.text('Otra adivinanza'));
      await tester.pump();
      expect(find.text(_riddles[1].$1), findsOneWidget);
      expect(find.text(_riddles[0].$2), findsNothing);
      expect(find.text('Ver respuesta'), findsOneWidget);

      await tester.tap(find.text('Otra adivinanza'));
      await tester.pump();
      await tester.tap(find.text('Otra adivinanza'));
      await tester.pump();
      expect(find.text(_riddles[0].$1), findsOneWidget);
    });

    testWidgets('cambiar de pestaña reinicia el contenido', (tester) async {
      await mount(tester);
      await tester.tap(find.text('Otro chiste'));
      await tester.pump();
      expect(find.text(_jokes[1]), findsOneWidget);
      await tester.tap(find.text('Adivinanzas'));
      await tester.pump();
      await tester.tap(find.text('Ver respuesta'));
      await tester.pump();
      await tester.tap(find.text('Chistes'));
      await tester.pump();
      expect(find.text(_jokes[0]), findsOneWidget);
      await tester.tap(find.text('Adivinanzas'));
      await tester.pump();
      expect(find.text(_riddles[0].$2), findsNothing);
    });

    Finder cards() => find.byType(OutlinedButton);

    Future<String> reveal(WidgetTester tester, int index) async {
      await tester.tap(cards().at(index));
      await tester.pump();
      return tester
          .widget<Text>(find.descendant(
              of: cards().at(index), matching: find.byType(Text)))
          .data!;
    }

    testWidgets('memoria: seis cartas tapadas y marcador en cero',
        (tester) async {
      await mount(tester);
      await tester.tap(find.text('Memoria'));
      await tester.pump();
      expect(find.text('Encuentra las parejas'), findsOneWidget);
      expect(find.text('0 de 3 parejas'), findsOneWidget);
      expect(cards(), findsNWidgets(6));
      for (var i = 1; i <= 6; i++) {
        expect(find.text('Carta $i'), findsOneWidget);
      }
    });

    testWidgets('memoria: una pareja distinta se tapa y bloquea el resto',
        (tester) async {
      await mount(tester);
      await tester.tap(find.text('Memoria'));
      await tester.pump();
      // El orden es aleatorio: se reparte de nuevo hasta que la segunda carta
      // vuelta no sea pareja de la primera.
      const other = 1;
      var first = await reveal(tester, 0);
      var second = await reveal(tester, other);
      for (var tries = 0; second == first && tries < 50; tries++) {
        await tester.tap(find.text('Nueva partida'));
        await tester.pump();
        first = await reveal(tester, 0);
        second = await reveal(tester, other);
      }
      expect(second, isNot(first));
      expect(find.text('Volver a tapar las cartas'), findsOneWidget);
      expect(find.text('0 de 3 parejas'), findsOneWidget);
      // Con dos cartas vueltas, las demás no responden.
      final blocked = cards()
          .evaluate()
          .map((e) => (e.widget as OutlinedButton).onPressed == null);
      expect(blocked.every((b) => b), isTrue);
      await tester.tap(find.text('Volver a tapar las cartas'));
      await tester.pump();
      expect(find.text('Volver a tapar las cartas'), findsNothing);
      expect(find.text('Carta 1'), findsOneWidget);
      expect(find.text('Carta ${other + 1}'), findsOneWidget);
    });

    testWidgets('memoria: encontrar todas las parejas lo celebra y se reinicia',
        (tester) async {
      await mount(tester);
      await tester.tap(find.text('Memoria'));
      await tester.pump();
      final matched = <int>{};
      var pairs = 0;
      while (pairs < 3) {
        final i =
            List.generate(6, (n) => n).firstWhere((n) => !matched.contains(n));
        final symbol = await reveal(tester, i);
        var found = false;
        for (var j = i + 1; j < 6 && !found; j++) {
          if (matched.contains(j)) continue;
          if (await reveal(tester, j) == symbol) {
            matched.addAll([i, j]);
            pairs++;
            found = true;
            expect(find.text('$pairs de 3 parejas'),
                pairs < 3 ? findsOneWidget : findsNothing);
          } else {
            // Tapar deja ambas cartas boca abajo: se vuelve a voltear la primera.
            await tester.tap(find.text('Volver a tapar las cartas'));
            await tester.pump();
            expect(find.text('Carta ${i + 1}'), findsOneWidget);
            await reveal(tester, i);
          }
        }
        expect(found, isTrue);
      }
      expect(find.text('¡Encontraste todas las parejas!'), findsOneWidget);
      // Las cartas encontradas ya no se pueden tocar.
      for (final e in cards().evaluate()) {
        expect((e.widget as OutlinedButton).onPressed, isNull);
      }

      await tester.tap(find.text('Nueva partida'));
      await tester.pump();
      expect(find.text('0 de 3 parejas'), findsOneWidget);
      expect(find.text('Carta 1'), findsOneWidget);
    });
  });
}
