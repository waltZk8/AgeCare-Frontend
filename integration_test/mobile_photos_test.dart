import 'package:agecare_app/features/controls/presentation/controls_panel.dart';
import 'dart:convert';
import 'package:agecare_app/features/photos/photos_panel.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:agecare_app/main.dart';
import 'package:agecare_app/core/config/app_config.dart';
import 'package:agecare_app/core/storage/token_storage.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (const bool.fromEnvironment('MOBILE_QA')) {
    final startedAt = DateTime.now().toUtc().toIso8601String();
    final result =
        File('${Directory.systemTemp.path}/agecare-photos-result.json');
    binding.allTestsPassed.future.then((passed) async {
      await result.writeAsString(
          jsonEncode({
            'passed': passed,
            'started_at': startedAt,
            'finished_at': DateTime.now().toUtc().toIso8601String(),
            'failures': binding.failureMethodsDetails
                .map((failure) => failure.toString())
                .toList()
          }),
          flush: true);
    });
  }

  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    final until = DateTime.now().add(const Duration(seconds: 35));
    while (DateTime.now().isBefore(until)) {
      await tester.pump(const Duration(milliseconds: 200));
      final exception = tester.takeException();
      if (exception != null) throw exception;
      if (finder.evaluate().isNotEmpty) return;
    }
    fail('No apareció el elemento esperado: $finder');
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    final deadline = DateTime.now().add(const Duration(seconds: 35));
    while (DateTime.now().isBefore(deadline)) {
      if (finder.evaluate().isNotEmpty) {
        final widget = tester.widget(finder);
        final disabled =
            (widget is ButtonStyleButton && widget.onPressed == null) ||
                (widget is IconButton && widget.onPressed == null);
        if (!disabled) break;
      }
      await tester.pump(const Duration(milliseconds: 200));
      final error = tester.takeException();
      if (error != null) throw error;
    }
    await tester.pump(const Duration(milliseconds: 400));
    await Scrollable.ensureVisible(tester.element(finder), alignment: .5);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(finder);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> login(WidgetTester tester, String role) async {
    await waitFor(tester, find.byKey(const Key('login-email')));
    await tester.enterText(
        find.byKey(const Key('login-email')), '$role.qa@example.com');
    await tester.enterText(
        find.byKey(const Key('login-password')), 'AgeCareTest123!');
    await tap(tester, find.byKey(const Key('login-submit')));
    await waitFor(
        tester,
        find.text(role == 'elder'
            ? '¡Hola, QA móvil elder!'
            : 'Hola, QA móvil $role'));
    if (role != 'elder') await waitFor(tester, find.text('Persona móvil QA'));
  }

  Future<void> logout(WidgetTester tester) async {
    await tap(tester, find.byTooltip('Mi cuenta'));
    await waitFor(tester, find.byKey(const Key('logout')));
    await tap(tester, find.byKey(const Key('logout')));
    await waitFor(tester, find.byKey(const Key('login-email')));
  }

  Future<void> ready(WidgetTester tester) async {
    final until = DateTime.now().add(const Duration(seconds: 35));
    while ((find.byType(LinearProgressIndicator).evaluate().isNotEmpty ||
            find.byType(ControlForm).evaluate().isNotEmpty) &&
        DateTime.now().isBefore(until)) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(ControlForm), findsNothing);
    final list = find.byType(Scrollable).first;
    tester.state<ScrollableState>(list).position.jumpTo(0);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> openHealth(WidgetTester tester) async {
    if (find.text('Persona móvil QA').evaluate().isNotEmpty) {
      await tap(tester, find.text('Persona móvil QA'));
    }
    await tap(tester, find.byKey(const Key('circle-tab-health')));
    await waitFor(tester, find.text('Salud y controles'));
    await ready(tester);
  }

  Future<void> leave(WidgetTester tester) async {
    await tap(tester, find.byTooltip('Mis círculos'));
    await waitFor(tester, find.byTooltip('Mi cuenta'));
    await logout(tester);
  }

  testWidgets('Fotos Android carga consentida visibilidad cuatro perfiles',
      (tester) async {
    expect(AppConfig.apiBaseUrl, 'http://10.0.2.2:8741');
    expect(const bool.fromEnvironment('MOBILE_QA'), true);
    await TokenStorage().clear();
    final caption = 'Foto local QA ${DateTime.now().millisecondsSinceEpoch}';
    await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          photoPickerProvider.overrideWithValue(({destination}) async =>
              base64Decode(
                  'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFElEQVR4nGNUrG1nwAaYsIoOWgkA6UABNdrOqTwAAAAASUVORK5CYII='))
        ],
        child: const AgeCareApp()));
    await login(tester, 'family');
    await openHealth(tester);
    await tap(tester, find.byKey(const Key('health-photos')));
    await waitFor(tester, find.byKey(const Key('photos-pick')));
    await tap(tester, find.byKey(const Key('photos-pick')));
    await waitFor(tester, find.byKey(const Key('photo-caption')));
    await tester.enterText(find.byKey(const Key('photo-caption')), caption);
    await tap(tester, find.byKey(const Key('photos-share')));
    await waitFor(tester, find.text('Compartir con el círculo'));
    await tap(tester, find.text('Compartir foto').last);
    await waitFor(tester, find.byKey(const Key('circle-photo')));
    expect(find.text(caption), findsOneWidget);
    final zoom = find.byKey(const Key('gallery-zoom'));
    await tester.scrollUntilVisible(zoom, 100,
        scrollable: find.byType(Scrollable).first);
    await tap(tester, zoom);
    expect(tester.widget<IconButton>(zoom).tooltip, 'Reducir foto');
    await tap(tester, find.byKey(const Key('circle-tab-chat')));
    await tap(tester, find.byKey(const Key('chat-photo')));
    await waitFor(
        tester, find.text('Foto para los integrantes autorizados del círculo'));
    await tap(tester, find.text('Enviar foto'));
    await waitFor(tester, find.text('Ver foto'));
    await tap(tester, find.text('Ver foto').last);
    await waitFor(tester, find.text('Foto del círculo'));
    await tap(tester, find.text('Cerrar'));
    await leave(tester);
    for (final role in ['caregiver', 'elder']) {
      await login(tester, role);
      await openHealth(tester);
      await tap(tester, find.byKey(const Key('health-photos')));
      await waitFor(tester, find.byKey(const Key('circle-photo')));
      expect(find.text(caption), findsOneWidget);
      expect(find.byKey(const Key('photos-pick')),
          role == 'caregiver' ? findsOneWidget : findsNothing);
      await leave(tester);
    }
    await login(tester, 'doctor');
    await openHealth(tester);
    await tap(tester, find.byKey(const Key('health-photos')));
    await waitFor(
        tester,
        find.text(
            'La foto o el permiso ya no están disponibles. Actualiza la galería.'));
    expect(find.byKey(const Key('circle-photo')), findsNothing);
    expect(find.byKey(const Key('photos-pick')), findsNothing);
    await leave(tester);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
