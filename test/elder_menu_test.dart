import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/patients/presentation/screens/patient_workspace_screen.dart';
import 'package:agecare_app/features/patients/presentation/screens/circle_overview.dart';

void main() {
  testWidgets('Familiar muestra resumen autorizado y monitoreo como simulación',
      (t) async {
    await t.pumpWidget(ProviderScope(
      overrides: [
        circleOverviewProvider('qa').overrideWith((_) async => {
              'date': '2026-11-07',
              'doses': [
                {
                  'time': '09:00',
                  'name': 'Ejemplo QA',
                  'dose': 'Dosis de prueba'
                }
              ],
            }),
        circleVitalsPreviewProvider('qa').overrideWith((_) async => {
              'items': [
                {'type': 'heart_rate', 'value': 72, 'unit': 'bpm'}
              ],
            }),
      ],
      child: MaterialApp(
          home: Scaffold(
              body: CircleHome(
        patientId: 'qa',
        name: 'Elena QA',
        elder: false,
        family: true,
        showCaregivers: true,
        unread: 2,
        onSelect: (_) {},
        onVitals: () {},
      ))),
    ));
    await t.pumpAndSettle();
    expect(find.text('Avisos sin leer: 2'), findsOneWidget);
    expect(
        find.text('SIMULACIÓN · Sin interpretación clínica'), findsOneWidget);
    expect(find.text('72 bpm'), findsOneWidget);
    expect(find.textContaining('Ejemplo QA'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final size in [
    const Size(360, 740),
    const Size(780, 360),
    const Size(1024, 768),
  ]) {
    testWidgets('inicio de adulto mayor a 200% en $size', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      int? selected;
      await t.pumpWidget(ProviderScope(
          overrides: [
            circleOverviewProvider('qa').overrideWith((_) async => {})
          ],
          child: MaterialApp(
              builder: (c, child) => MediaQuery(
                  data: MediaQuery.of(c)
                      .copyWith(textScaler: const TextScaler.linear(2)),
                  child: child!),
              home: Scaffold(
                  body: CircleHome(
                patientId: 'qa',
                name: 'Elena QA',
                elder: true,
                compact: size.width > size.height && size.height < 480,
                showCaregivers: false,
                onSelect: (v) => selected = v,
                onMood: (_) {},
              )))));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.byKey(const Key('elder-photos')), 120);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('elder-photos')));
      expect(selected, 5);
      expect(find.byType(NavigationBar), findsNothing);
      expect(t.takeException(), isNull);
      if (size.width > 600) {
        expect(t.getTopLeft(find.byKey(const Key('elder-photos'))).dx,
            greaterThan(t.getTopLeft(find.byKey(const Key('home-chat'))).dx));
      }
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
