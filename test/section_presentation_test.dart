import 'package:agecare_app/core/theme/app_theme.dart';
import 'package:agecare_app/core/theme/section_widgets.dart';
import 'package:agecare_app/features/settings/accessibility_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return x >= y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
}

void main() {
  testWidgets('encabezado y velos por sección a 200% en los tres acentos',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final dark in [false, true]) {
      for (final highContrast in [false, true]) {
        for (final accent in AgeCareAccent.values) {
          final theme = dark
              ? AppTheme.dark(accent: accent, highContrast: highContrast)
              : AppTheme.light(accent: accent, highContrast: highContrast);
          const surfaceKey = Key('section-surface-test');
          await tester.pumpWidget(MaterialApp(
            key: ValueKey((dark, highContrast, accent)),
            theme: theme,
            home: MediaQuery(
                data: MediaQueryData(
                  size: const Size(360, 640),
                  textScaler: const TextScaler.linear(2),
                  highContrast: highContrast,
                  disableAnimations: true,
                ),
                child: const Scaffold(
                    body: SectionSurface(
                  key: surfaceKey,
                  tone: SectionTone.caregivers,
                  child: SectionHeading(
                      title: 'Cuidadoras y cuidadores',
                      icon: Icons.volunteer_activism_outlined,
                      tone: SectionTone.caregivers,
                      description: 'Servicios declarados'),
                ))),
          ));
          expect(find.text('Cuidadoras y cuidadores'), findsOneWidget);
          final surface = tester
              .widgetList<DecoratedBox>(find.descendant(
                  of: find.byKey(surfaceKey),
                  matching: find.byType(DecoratedBox)))
              .first;
          final decoration = surface.decoration as BoxDecoration;
          final background = Color.alphaBlend(
              decoration.color!, theme.scaffoldBackgroundColor);
          final heading =
              tester.widget<Text>(find.text('Cuidadoras y cuidadores'));
          expect(contrast(heading.style!.color!, background),
              greaterThanOrEqualTo(4.5));
          expect(find.byType(BackdropFilter), findsNothing);
          final ctx = tester.element(find.byKey(surfaceKey));
          expect(SectionTone.caregivers.tint(ctx),
              isNot(SectionTone.photos.tint(ctx)));
          for (final tone in SectionTone.values) {
            expect(contrast(tone.accent(ctx), tone.background(ctx)),
                greaterThanOrEqualTo(4.5));
          }
          if (highContrast) {
            expect(decoration.color, theme.colorScheme.surface);
            expect((decoration.border! as Border).top.width, 2);
            expect(decoration.boxShadow, isEmpty);
          } else {
            expect(decoration.color!.a, lessThan(1));
          }
          expect(tester.takeException(), isNull);
        }
      }
    }
  });
}
