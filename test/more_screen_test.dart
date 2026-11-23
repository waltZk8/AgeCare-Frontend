import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/settings/accessibility_preferences.dart';
import 'package:agecare_app/features/settings/more_screen.dart';
import 'package:agecare_app/main.dart';
import 'accessibility_preferences_test.dart' show StoreFake;

void main() {
  test('el tamaño elegido nunca reduce el texto mayor del sistema', () {
    expect(const MinimumTextScaler(TextScaler.linear(2.5), 2).scale(16), 40);
    expect(const MinimumTextScaler(TextScaler.linear(1), 2).scale(16), 32);
  });

  testWidgets('Más permite activar preferencias a 320 px y texto al 200 %',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = StoreFake();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        accessibilityProvider
            .overrideWith((ref) => AccessibilityController(store))
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: const MoreScreen(showPreferences: true),
      ),
    ));
    await tester.pumpAndSettle();
    final choice = find.byKey(const Key('text-scale-2.0'));
    await tester.scrollUntilVisible(choice, 120);
    await Scrollable.ensureVisible(tester.element(choice), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(choice);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(choice).selected, true);
    final contrast = find.byKey(const Key('high-contrast'));
    await tester.scrollUntilVisible(contrast, 100);
    await Scrollable.ensureVisible(tester.element(contrast), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(contrast);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(contrast).value, true);
    expect(store.value, contains('"contrast":true'));
    expect(tester.takeException(), isNull);
  });
}
