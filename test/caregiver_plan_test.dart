import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/marketplace/caregiver_plan_screen.dart';
import 'console_integration_test.dart' show mount;
import 'caregiver_reviews_test.dart' show ReviewSession;

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;
  const features = [
    'family_photos',
    'job_offers',
    'featured_profile',
    'extended_reports'
  ];
  testWidgets(
      'L6 gratis conserva cuidado y ofrece premium sin activar ni cobrar',
      (t) async {
    final paths = <String>[];
    await mount(t, const CaregiverPlanScreen(), (r) {
      paths.add(r.path);
      return {
        'plan': 'free',
        'features': {for (final f in features) f: false}
      };
    }, overrides: [
      sessionProvider.overrideWith(() => ReviewSession(RoleType.caregiver))
    ]);
    expect(find.text('Plan Gratis'), findsOneWidget);
    await t.ensureVisible(
        find.widgetWithText(OutlinedButton, 'Ofertas de trabajo'));
    await t.tap(find.widgetWithText(OutlinedButton, 'Ofertas de trabajo'));
    await t.pumpAndSettle();
    expect(find.textContaining('Disponible con el plan Pro. Sin cobro'),
        findsOneWidget);
    expect(paths, ['/caregiver-plan']);
    await t.scrollUntilVisible(
        find.textContaining('siguen siendo gratuitos'), -160,
        scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('siguen siendo gratuitos'), findsOneWidget);
  });
  testWidgets('Mi plan informa el precio y abre Soporte sin activar Pro',
      (t) async {
    final paths = <String>[];
    await mount(t, const CaregiverPlanScreen(), (r) {
      paths.add(r.path);
      if (r.path.startsWith('/support')) return {'items': []};
      return {
        'plan': 'free',
        'features': {for (final f in features) f: false}
      };
    }, overrides: [
      sessionProvider.overrideWith(() => ReviewSession(RoleType.caregiver))
    ]);
    expect(
        find.textContaining(r'$2.990 al mes o $29.990 al año'), findsOneWidget);
    final support = find.text('Solicitar Pro por Soporte');
    await t.scrollUntilVisible(support, 160,
        scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(support.hitTestable());
    await t.pumpAndSettle();
    expect(find.text('Soporte'), findsOneWidget);
    expect(paths.where((p) => p.startsWith('/caregiver-plan')),
        ['/caregiver-plan']);
  });

  testWidgets('L6 premium consulta ofertas e historial con datos del servidor',
      (t) async {
    await mount(t, const CaregiverPlanScreen(), (r) {
      if (r.path.endsWith('/offers')) {
        return {
          'items': [
            {
              'title': 'Oferta QA',
              'description': 'Ficticia',
              'contact': 'Contacto QA'
            }
          ],
          'has_more': false
        };
      }
      if (r.path.endsWith('/history')) {
        return {
          'items': [
            {'date': '2026-01-01', 'text': 'Control propio'}
          ],
          'has_more': false
        };
      }
      return {
        'plan': 'premium',
        'features': {for (final f in features) f: true}
      };
    }, overrides: [
      sessionProvider.overrideWith(() => ReviewSession(RoleType.caregiver))
    ]);
    await t.ensureVisible(
        find.widgetWithText(OutlinedButton, 'Ofertas de trabajo'));
    await t.tap(find.widgetWithText(OutlinedButton, 'Ofertas de trabajo'));
    await t.pumpAndSettle();
    expect(find.text('Oferta QA'), findsOneWidget);
    await t.ensureVisible(find.text('Historial extendido'));
    await t.tap(find.text('Historial extendido'));
    await t.pumpAndSettle();
    expect(find.text('Control propio'), findsOneWidget);
    expect(find.text('Oferta QA'), findsNothing);
  });
  testWidgets('L6 familiar no consulta ni muestra controles de cuidadora',
      (t) async {
    var calls = 0;
    await mount(t, const CaregiverPlanScreen(), (r) {
      calls++;
      return {};
    }, overrides: [
      sessionProvider.overrideWith(() => ReviewSession(RoleType.family))
    ]);
    expect(calls, 0);
    expect(find.text('Disponible para Cuidador.'), findsOneWidget);
  });
}
