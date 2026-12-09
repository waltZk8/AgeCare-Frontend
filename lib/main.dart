import 'features/controls/data/clinical_file_cache.dart';
import 'dart:math' as math;
import 'core/diagnostics/app_diagnostics.dart';
import 'features/settings/accessibility_preferences.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'features/photos/photo_recovery.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';

import 'core/router/app_router.dart';
import 'core/reminders/reminder_service.dart';
import 'core/reminders/reminder_work.dart';
import 'core/reminders/care_alarm.dart';
import 'core/reminders/incoming_help.dart';
import 'core/reminders/local_notices.dart';
import 'core/reminders/mobile_push.dart';
import 'core/providers/core_providers.dart';
import 'features/auth/presentation/providers/session_provider.dart';
import 'features/elder_pairing/pairing_repository.dart';
import 'features/notifications/notifications_screen.dart';
import 'core/theme/app_theme.dart';
import 'features/settings/terms_gate.dart';

void main() {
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
  final recovery = initializePhotoRecovery();
  runApp(ProviderScope(child: AgeCareApp(startupRecovery: recovery)));
  unawaited(initializeReminderWork().catchError((Object _) {}));
}

class _InterruptedPickerNotice extends StatefulWidget {
  final Widget child;
  final bool interrupted;
  const _InterruptedPickerNotice(
      {required this.child, required this.interrupted});
  @override
  State<_InterruptedPickerNotice> createState() => _InterruptedPickerState();
}

class _InterruptedPickerState extends State<_InterruptedPickerNotice> {
  bool visible = true;
  @override
  Widget build(BuildContext context) => Column(children: [
        if (widget.interrupted && visible)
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

class AgeCareApp extends ConsumerStatefulWidget {
  final bool pickerInterrupted;
  final Future<PhotoRecoveryResult>? startupRecovery;
  const AgeCareApp(
      {super.key, this.pickerInterrupted = false, this.startupRecovery});

  @override
  ConsumerState<AgeCareApp> createState() => _AgeCareAppState();
}

class _AgeCareAppState extends ConsumerState<AgeCareApp>
    with WidgetsBindingObserver {
  late final MobilePush _push;
  late final GoRouter _router;
  late final StreamSubscription<void> _pushTaps, _localTaps;
  StreamSubscription<String>? _careChanges;
  StreamSubscription<String>? _fileAccessDenied;
  StreamSubscription<void>? _careTaps;
  StreamSubscription<void>? _helpTaps;
  bool _takingCareTap = false;
  bool _pickerInterrupted = false;

  Future<void> _restorePhoto(Future<PhotoRecoveryResult> pending) async {
    final result = await pending;
    if (!mounted) return;
    if (result.photo case final photo?) {
      final session = ref.read(sessionProvider);
      if (session.isLoading ||
          session.valueOrNull?.id == photo.destination.user) {
        ref.read(recoveredPhotoProvider.notifier).state = photo;
      }
    } else if (result.interrupted) {
      setState(() => _pickerInterrupted = true);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.startupRecovery case final pending?) {
      unawaited(_restorePhoto(pending));
    }
    final local = ref.read(localNoticesProvider);
    _push = ref.read(mobilePushProvider);
    _router = ref.read(routerProvider);
    _router.routerDelegate.addListener(_openInbox);
    ref.listenManual(termsGateProvider, (_, next) {
      if (canOpenAfterTerms(next)) {
        _openInbox();
        _openCareAlarm();
      }
    });
    _push.refreshInbox = () {
      if (mounted) ref.invalidate(noticesFeedProvider);
    };
    _pushTaps = _push.taps.listen((_) => _openInbox());
    _localTaps = local.taps.listen((_) => _push.openInbox());
    AndroidCareAlarms.listen();
    _careTaps = AndroidCareAlarms.taps.listen((_) => _openCareAlarm());
    _helpTaps = AndroidCareAlarms.helpTaps.listen((_) => _openCareAlarm());
    unawaited(local.init().then((_) {
      if (mounted && local.openedFromInbox) _push.openInbox();
    }).catchError((Object _) {}));
    ref.listenManual(sessionProvider, (previous, next) {
      if (next.isLoading || next.hasError) return;
      final owner = ref.read(recoveredPhotoProvider)?.destination.user;
      if (owner != null && next.valueOrNull?.id != owner) {
        ref.read(recoveredPhotoProvider.notifier).state = null;
      }
      final user = next.valueOrNull;
      unawaited(ref.read(clinicalFileCacheProvider).bindOwner(user?.id));
      if (user != null && _careChanges == null) {
        _fileAccessDenied =
            ref.read(apiClientProvider).circleDenied.listen((patient) {
          unawaited(ref.read(clinicalFileCacheProvider).leaveCircle(patient));
        });
        _careChanges =
            ref.read(apiClientProvider).careChanges.listen((patient) {
          if (!mounted) return;
          final session = ref.read(sessionProvider);
          if (!session.isLoading &&
              !session.hasError &&
              session.valueOrNull != null) {
            unawaited(ref
                .read(reminderServiceProvider)
                .reconcile(patient)
                .then<void>((_) {})
                .catchError((Object _) {}));
          }
        });
      }
      _syncReminders(user?.id);
      unawaited(_push.bind(user?.id));
      _openInbox();
      _openCareAlarm();
    }, fireImmediately: true);
  }

  void _openCareAlarm() {
    if (!AndroidCareAlarms.supported ||
        _takingCareTap ||
        !canOpenAfterTerms(ref.read(termsGateProvider))) {
      return;
    }
    final session = ref.read(sessionProvider);
    if (session.isLoading ||
        session.hasError ||
        session.valueOrNull?.canUseCircle != true) {
      return;
    }
    final owner = session.valueOrNull!.id;
    _takingCareTap = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (!mounted || !canOpenAfterTerms(ref.read(termsGateProvider))) return;
        final current = ref.read(sessionProvider);
        if (current.isLoading ||
            current.hasError ||
            current.valueOrNull?.id != owner) {
          return;
        }
        final help =
            await AndroidIncomingHelp.takeTap().catchError((Object _) => null);
        if (!mounted || ref.read(sessionProvider).valueOrNull?.id != owner) {
          return;
        }
        if (help != null && RegExp(r'^[0-9a-f-]{36}$').hasMatch(help)) {
          unawaited(_router.push<void>('/help/respond/$help'));
          return;
        }
        final ids = await AndroidCareAlarms.takeTap();
        if (!mounted ||
            ids == null ||
            ref.read(sessionProvider).valueOrNull?.id != owner) {
          return;
        }
        unawaited(_router.push<void>('/reminder/open/${ids.join(',')}'));
      } catch (_) {
        // A native bridge failure must not block sign-in or normal navigation.
      } finally {
        _takingCareTap = false;
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _syncReminders(String? owner) {
    final reminders = ref.read(reminderServiceProvider);
    unawaited(reminders
        .bind(owner)
        .then((_) => reminders.reconcileAll())
        .catchError((Object _) {}));
  }

  void _openInbox() {
    if (!_push.pendingTap || !canOpenAfterTerms(ref.read(termsGateProvider))) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_push.pendingTap ||
          !canOpenAfterTerms(ref.read(termsGateProvider))) {
        return;
      }
      final session = ref.read(sessionProvider);
      if (session.isLoading ||
          session.hasError ||
          session.valueOrNull?.canUseCircle != true) {
        return;
      }
      final stack = _router.routerDelegate.currentConfiguration;
      if (stack.isEmpty || stack.isError) return;
      final current = stack.last.matchedLocation;
      if (const {'/loading', '/login', '/register', pairingLoginPath}
          .contains(current)) {
        return;
      }
      _push.pendingTap = false;
      ref.invalidate(noticesFeedProvider);
      const inbox = '/notifications';
      if (current == inbox) return;
      if (stack.matches.whereType<RouteMatch>().any(
            (match) => match.matchedLocation == inbox,
          )) {
        _router.routerDelegate.navigatorKey.currentState?.popUntil(
            (route) => route.settings.name == inbox || route.isFirst);
      } else {
        unawaited(_router.push<void>(inbox));
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final session = ref.read(sessionProvider);
    if (session.isLoading) return;
    if (session.hasError) {
      ref.invalidate(sessionProvider);
      return;
    }
    final owner = session.valueOrNull?.id;
    if (owner != null) {
      unawaited(ref.read(sessionProvider.notifier).verifyOnResume());
    }
    _syncReminders(owner);
    unawaited(_push.bind(owner, refresh: true));
    _openCareAlarm();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router.routerDelegate.removeListener(_openInbox);
    unawaited(_pushTaps.cancel());
    unawaited(_localTaps.cancel());
    unawaited(_careChanges?.cancel());
    unawaited(_fileAccessDenied?.cancel());
    unawaited(_careTaps?.cancel());
    unawaited(_helpTaps?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final preferences = ref.watch(accessibilityProvider);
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
            child: _InterruptedPickerNotice(
              interrupted: widget.pickerInterrupted || _pickerInterrupted,
              child: child!,
            ));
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
