import 'dart:math' as math;
import 'core/diagnostics/app_diagnostics.dart';
import 'features/settings/accessibility_preferences.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/router/app_router.dart';
import 'core/reminders/reminder_service.dart';
import 'features/auth/presentation/providers/session_provider.dart';
import 'core/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    AppDiagnostics.record(DiagnosticKind.frameworkError);
    if (kDebugMode) {
      FlutterError.presentError(details);
    }
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    AppDiagnostics.record(DiagnosticKind.platformError);
    return true;
  };
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      // Consume interrupted picker data without attaching it to a new account
      // or circle. The user selects again and explicitly confirms sharing.
      await ImagePicker().retrieveLostData();
    } catch (_) {/* A cancelled selection must never block sign-in. */}
  }
  runApp(const ProviderScope(child: AgeCareApp()));
}

class AgeCareApp extends ConsumerWidget {
  const AgeCareApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final preferences = ref.watch(accessibilityProvider);
    ref.listen(sessionProvider, (_, next) {
      unawaited(ref
          .read(reminderServiceProvider)
          .bind(next.valueOrNull?.id)
          .catchError((Object _) {
        /* No bloquear el acceso por un fallo del sistema de avisos. */
      }));
    });
    return MaterialApp.router(
      title: 'AgeCare',
      locale: const Locale('es', 'CL'),
      supportedLocales: const [Locale('es', 'CL'), Locale('es')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(
          highContrast: preferences.highContrast, accent: preferences.accent),
      highContrastTheme:
          AppTheme.light(highContrast: true, accent: preferences.accent),
      darkTheme: AppTheme.dark(
          highContrast: preferences.highContrast, accent: preferences.accent),
      highContrastDarkTheme:
          AppTheme.dark(highContrast: true, accent: preferences.accent),
      themeMode: preferences.darkMode ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
            data: media.copyWith(
                textScaler:
                    MinimumTextScaler(media.textScaler, preferences.scale),
                highContrast: media.highContrast || preferences.highContrast),
            child: child!);
      },
      routerConfig: router,
    );
  }
}

class MinimumTextScaler extends TextScaler {
  final TextScaler system;
  final double minimum;
  const MinimumTextScaler(this.system, this.minimum);
  @override
  double scale(double fontSize) =>
      math.max(system.scale(fontSize), fontSize * minimum);
  @override
  double get textScaleFactor => scale(16) / 16;
}
