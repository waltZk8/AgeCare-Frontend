import 'package:agecare_app/core/config/app_config.dart';
import 'package:agecare_app/core/storage/token_storage.dart';
import 'package:agecare_app/features/marketplace/market_screen.dart';
import 'package:agecare_app/features/notifications/notifications_screen.dart';
import 'package:agecare_app/features/settings/more_screen.dart';
import 'package:agecare_app/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'mobile_medications_test.dart' as regression;

void main() {
  // Its native result file records the entire suite, including this test.
  regression.main();
  Future<void> wait(WidgetTester t, Finder f) async {
    final deadline = DateTime.now().add(const Duration(seconds: 40));
    while (DateTime.now().isBefore(deadline)) {
      await t.pump(const Duration(milliseconds: 200));
      final error = t.takeException();
      if (error != null) throw error;
      if (f.evaluate().isNotEmpty) return;
    }
    fail('Elemento no disponible: $f');
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await wait(t, f);
    await Scrollable.ensureVisible(t.element(f), alignment: .5);
    await t.pump(const Duration(milliseconds: 350));
    await t.tap(f);
    await t.pump(const Duration(milliseconds: 350));
  }

  Future<void> login(WidgetTester t, String role) async {
    await wait(t, find.byKey(const Key('login-email')));
    await t.enterText(
        find.byKey(const Key('login-email')), '$role.qa@example.com');
    await t.enterText(
        find.byKey(const Key('login-password')), 'AgeCareTest123!');
    await tap(t, find.byKey(const Key('login-submit')));
    await wait(t, find.text('Hola, QA móvil $role'));
  }

  Future<void> logout(WidgetTester t) async {
    await tap(t, find.byTooltip('Mi cuenta'));
    await tap(t, find.byKey(const Key('logout')));
    await wait(t, find.byKey(const Key('login-email')));
  }

  Future<void> more(WidgetTester t) async {
    await tap(t, find.byTooltip('Más y accesibilidad'));
    await wait(t, find.byType(MoreScreen));
  }

  Future<void> closeMarket(WidgetTester t) async {
    await tap(t, find.byTooltip('Volver')); // conversation -> inbox
    await tap(t, find.byTooltip('Volver')); // inbox -> More
    await wait(t, find.byType(MoreScreen));
    await tap(t, find.byTooltip('Atrás'));
    await t.pump(const Duration(milliseconds: 400));
  }

  testWidgets(
      'Plan maestro Android accesibilidad avisos consultas y asistente sin proveedor',
      (t) async {
    expect(const bool.fromEnvironment('MOBILE_QA'), true);
    expect(AppConfig.apiBaseUrl, 'http://10.0.2.2:8741');
    await TokenStorage().clear();
    await t
        .pumpWidget(ProviderScope(key: UniqueKey(), child: const AgeCareApp()));
    await login(t, 'family');
    await more(t);
    await tap(t, find.text('Configuración'));
    final dark = find.byKey(const Key('appearance-dark'));
    await tap(t, dark);
    expect(Theme.of(t.element(dark)).brightness, Brightness.dark);
    await tap(t, dark);
    await tap(t, find.byKey(const Key('text-scale-1.25')));
    expect(
        t.widget<ChoiceChip>(find.byKey(const Key('text-scale-1.25'))).selected,
        true);
    await tap(t, find.byKey(const Key('high-contrast')));
    expect(
        t.widget<SwitchListTile>(find.byKey(const Key('high-contrast'))).value,
        true);
    // Reset test-only choices so the next person's demo stays predictable.
    await tap(t, find.byKey(const Key('text-scale-1.0')));
    await tap(t, find.byKey(const Key('high-contrast')));
    await tap(t, find.byTooltip('Atrás'));
    await t.pump(const Duration(milliseconds: 400));
    await tap(t, find.text('Avisos'));
    await wait(t, find.byType(NotificationsScreen));
    await wait(t, find.text('Novedades de tus círculos'));
    await tap(t, find.byTooltip('Atrás'));
    await t.pump(const Duration(milliseconds: 400));
    await tap(t, find.text('Cuidadoras y cuidadores'));
    await wait(t, find.byType(MarketScreen));
    await wait(t, find.byKey(const Key('market-search')));
    await t.enterText(find.byKey(const Key('market-search')), 'QA');
    await tap(t, find.widgetWithText(ElevatedButton, 'Buscar'));
    await wait(t, find.text('Cuidador QA de demostración'));
    await tap(t, find.text('Cuidador QA de demostración'));
    final contact = find.byWidgetPredicate(
      (widget) =>
          widget is ElevatedButton &&
          (widget.key as ValueKey?)?.value.toString().startsWith('contact-') ==
              true,
    );
    await tap(t, contact);
    await t.pump(const Duration(seconds: 1));
    if (find.text('Reabrir consulta').evaluate().isNotEmpty) {
      await tap(t, find.text('Reabrir consulta'));
      await tap(t, find.widgetWithText(ElevatedButton, 'Confirmar'));
    }
    await wait(t, find.byKey(const Key('market-message')));
    final tag = DateTime.now().millisecondsSinceEpoch;
    final question = 'Consulta ficticia móvil $tag';
    await t.enterText(find.byKey(const Key('market-message')), question);
    await tap(t, find.byKey(const Key('market-send')));
    await wait(t, find.text(question));
    await closeMarket(t);
    await logout(t);
    await login(t, 'caregiver');
    await more(t);
    await tap(t, find.text('Cuidadoras y cuidadores'));
    await wait(t, find.byKey(const Key('market-profile-save')));
    await tap(t, find.byKey(const Key('market-inbox')));
    await wait(t, find.text('QA móvil family'));
    await tap(t, find.text('QA móvil family'));
    await wait(t, find.text(question));
    await t.enterText(
        find.byKey(const Key('market-message')), 'Respuesta ficticia $tag');
    await tap(t, find.byKey(const Key('market-send')));
    await wait(t, find.text('Respuesta ficticia $tag'));
    await closeMarket(t);
    await tap(t, find.text('Persona móvil QA'));
    await tap(t, find.byKey(const Key('circle-tab-register')));
    await tap(t, find.text('Confirmar medicamento'));
    await wait(t, find.byKey(const Key('med-doses-tab')));
    expect(
        t.widget<ChoiceChip>(find.byKey(const Key('med-doses-tab'))).selected,
        true);
    await tap(t, find.byTooltip('Mis círculos'));
    await logout(t);
    await login(t, 'family');
    await more(t);
    await tap(t, find.text('Cuidadoras y cuidadores'));
    await tap(t, find.byKey(const Key('market-inbox')));
    await wait(t, find.text('Cuidador QA de demostración'));
    await tap(t, find.text('Cuidador QA de demostración'));
    await wait(t, find.text('Respuesta ficticia $tag'));
    await tap(t, find.text('Aceptar consulta'));
    await tap(t, find.widgetWithText(ElevatedButton, 'Confirmar'));
    await wait(t, find.text('Conversación · Aceptada'));
    expect(find.byKey(const Key('market-message')), findsNothing);
    await closeMarket(t);
    await tap(t, find.text('Persona móvil QA'));
    await wait(t, find.byKey(const Key('home-caregivers')));
    await tap(t, find.text('Cambiar de círculo'));
    await wait(t, find.text('Ver todos los círculos e invitaciones'));
    await t.binding.handlePopRoute();
    await t.pump(const Duration(milliseconds: 400));
    await tap(t, find.byKey(const Key('circle-tab-chat')));
    await wait(t, find.text('💬 Mensajes'));
    await tap(t, find.text('🖼️ Fotos'));
    await wait(t, find.byKey(const Key('photos-refresh')));
    await tap(t, find.byKey(const Key('circle-tab-record')));
    await tap(t, find.byTooltip('Consultar el asistente de este círculo'));
    await wait(t, find.byKey(const Key('assistant-question')));
    await t.enterText(find.byKey(const Key('assistant-question')),
        'Consulta ficticia del círculo');
    await tap(t, find.byKey(const Key('assistant-send')));
    await wait(
        t, find.text('La IA todavía no está habilitada en el servidor.'));
    expect(find.text('Fuentes consultadas'), findsNothing);
    await tap(t, find.byType(CloseButton));
    await t.pump(const Duration(milliseconds: 400));
    await tap(t, find.byKey(const Key('circle-tab-agenda')));
    await wait(t, find.byType(CalendarDatePicker));
    await tap(t, find.byTooltip('Mis círculos'));
    await logout(t);
    await wait(t, find.byKey(const Key('login-email')));
    await t.enterText(
        find.byKey(const Key('login-email')), 'elder.qa@example.com');
    await t.enterText(
        find.byKey(const Key('login-password')), 'AgeCareTest123!');
    await tap(t, find.byKey(const Key('login-submit')));
    await wait(t, find.text('AgeCare · Inicio'));
    await wait(t, find.text('¡Hola, QA móvil elder!'));
    expect(find.byKey(const Key('home-caregivers')), findsNothing);
    await tap(t, find.text('Necesito ayuda'));
    await wait(t, find.text('Preparar mensaje'));
    expect(find.textContaining('no es un aviso de emergencia'), findsOneWidget);
    await tap(t, find.text('Volver'));
    await tap(t, find.byKey(const Key('elder-entertainment')));
    await tap(t, find.text('Memoria y pasatiempos'));
    await tap(t, find.text('Memoria'));
    await tap(t, find.text('Carta 1'));
    await wait(t, find.text('Nueva partida'));
    await tap(t, find.text('Chistes'));
    await tap(t, find.text('Otro chiste'));
    await wait(
        t, find.text('¿Cómo se despiden los químicos? Ácido un placer.'));
    await tap(t, find.byTooltip('Atrás'));
    await tap(t, find.byKey(const Key('circle-tab-record')));
    await tap(t, find.text('Bien'));
    await tap(t, find.text('Preparar mensaje'));
    await wait(t, find.byKey(const Key('chat-draft')));
    expect(
        t
            .widget<TextField>(find.byKey(const Key('chat-draft')))
            .controller
            ?.text,
        'Hoy me siento bien.');
    expect(find.text('Hoy me siento bien.'), findsOneWidget);
    await tap(t, find.byKey(const Key('circle-tab-more')));
    await tap(t, find.text('Salir de todos modos'));
    await wait(t, find.text('Mi perfil'));
    await tap(t, find.text('Mi círculo'));
    await wait(t, find.text('AgeCare · Mi círculo'));
  }, timeout: const Timeout(Duration(minutes: 7)));
}
