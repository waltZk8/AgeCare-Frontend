import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/core/theme/app_theme.dart';
import 'package:agecare_app/features/auth/presentation/screens/login_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  double contrast(Color a, Color b) {
    final x = a.computeLuminance(), y = b.computeLuminance();
    return (max(x, y) + .05) / (min(x, y) + .05);
  }

  test('texto de marca, botones y superficies cumple contraste AA', () {
    for (final c in [
      AppTheme.light().colorScheme,
      AppTheme.dark().colorScheme
    ]) {
      for (final pair in [
        (c.primary, c.onPrimary),
        (c.secondary, c.onSecondary),
        (c.tertiary, c.onTertiary),
        (c.primaryContainer, c.onPrimaryContainer),
        (c.surface, c.onSurface),
        (c.surface, c.onSurfaceVariant),
        (c.error, c.onError)
      ]) {
        expect(contrast(pair.$1, pair.$2), greaterThanOrEqualTo(4.5));
      }
    }
  });
  for (final scale in [1.0, 2.0]) {
    testWidgets(
        'inicio con paleta del logo y texto al ${scale * 100}% sin desbordamiento',
        (t) async {
      t.view.physicalSize = const Size(420, 920);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final fonts = FontLoader('NunitoSans')
        ..addFont(rootBundle.load('assets/fonts/NunitoSans.ttf'));
      await t.runAsync(() => fonts.load());
      final icons = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await t.runAsync(() => icons.load());
      const capture = Key('brand-preview');
      await t.pumpWidget(RepaintBoundary(
          key: capture,
          child: ProviderScope(
              child: MaterialApp(
                  theme: AppTheme.light(),
                  debugShowCheckedModeBanner: false,
                  builder: (c, child) => MediaQuery(
                      data: MediaQuery.of(c)
                          .copyWith(textScaler: TextScaler.linear(scale)),
                      child: child!),
                  home: const LoginScreen()))));
      await t.pumpAndSettle();
      await t.runAsync(() => precacheImage(
          const AssetImage('demo-web/assets/agecare-logo-transparente.png'),
          t.element(find.byType(LoginScreen))));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      if (scale == 1 && const bool.fromEnvironment('CAPTURE_QA')) {
        final boundary =
            t.renderObject<RenderRepaintBoundary>(find.byKey(capture));
        await t.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          final directory = await Directory('build/qa').create(recursive: true);
          await File('${directory.path}/inicio-paleta-logo.png')
              .writeAsBytes(png!.buffer.asUint8List());
          image.dispose();
        });
      }
      await t.ensureVisible(find.byKey(const Key('login-submit')));
      await t.pumpAndSettle();
      expect(
          find.byKey(const Key('login-submit')).hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
