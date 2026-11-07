import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/patients/presentation/screens/patient_workspace_screen.dart';

void main() {
  for (final size in [const Size(420, 850), const Size(1024, 768)]) {
    testWidgets('menú adulto mayor accesible a 200% en $size', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      int? selected;
      await t.pumpWidget(MaterialApp(
          builder: (c, child) => MediaQuery(
              data: MediaQuery.of(c)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: child!),
          home: Scaffold(body: ElderMenu(onSelect: (v) => selected = v))));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('elder-photos')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('elder-photos')));
      expect(selected, 5);
      expect(find.byType(NavigationBar), findsNothing);
      expect(t.takeException(), isNull);
      if (size.width > 600) {
        expect(
            t.getTopLeft(find.byKey(const Key('elder-photos'))).dx,
            greaterThan(
                t.getTopLeft(find.byKey(const Key('circle-tab-chat'))).dx));
      }
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
