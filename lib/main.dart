import 'dart:math' as math;
import 'core/diagnostics/app_diagnostics.dart';
import 'features/settings/accessibility_preferences.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'features/photos/photo_recovery.dart';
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
  final recovery = await recoverAndroidPhoto();
  runApp(ProviderScope(
      overrides: [recoveredPhotoProvider.overrideWith((_) => recovery.photo)],
      child: AgeCareApp(
          pickerInterrupted: recovery.interrupted && recovery.photo == null)));
}

class _InterruptedPickerNotice extends StatefulWidget {
  final Widget child;
  const _InterruptedPickerNotice({required this.child});
  @override
  State<_InterruptedPickerNotice> createState() => _InterruptedPickerState();
}

class _InterruptedPickerState extends State<_InterruptedPickerNotice> {
  bool visible = true;
  @override
  Widget build(BuildContext context) => Column(children: [
        if (visible)
          Material(
              child: SafeArea(
                  bottom: false,
                  child: ListTile(
                      title: const Text(
                          'La selección de foto se interrumpió. Abre el círculo y vuelve a elegirla.'),
                      trailing: IconButton(
                          tooltip: 'Cerrar aviso',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => visible = false))))),
        Expanded(child: widget.child),
      ]);
}

class AgeCareApp extends ConsumerWidget {
  final bool pickerInterrupted;
  const AgeCareApp({super.key, this.pickerInterrupted = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final preferences = ref.watch(accessibilityProvider);
    ref.listen(sessionProvider, (previous, next) {
      final owner = ref.read(recoveredPhotoProvider)?.destination.user;
      if (owner != null && !next.isLoading && next.valueOrNull?.id != owner) {
        ref.read(recoveredPhotoProvider.notifier).state = null;
      }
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
            child: pickerInterrupted
                ? _InterruptedPickerNotice(child: child!)
                : child!);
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
