import 'package:agecare_app/core/reminders/local_notices.dart';
import 'package:agecare_app/features/settings/terms_gate.dart';
import 'package:agecare_app/features/notifications/call_actions.dart';
import 'dart:async';
import 'package:agecare_app/core/reminders/incoming_help.dart';

import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/core/reminders/mobile_push.dart';
import 'package:agecare_app/core/reminders/reminder_service.dart';
import 'package:agecare_app/core/router/app_router.dart';
import 'package:agecare_app/core/theme/app_theme.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/notifications/help_alarm_screen.dart';
import 'package:agecare_app/features/notifications/notifications_screen.dart';
import 'package:agecare_app/features/notifications/phone_push_settings.dart';
import 'package:agecare_app/features/notifications/reminder_settings.dart';
import 'package:agecare_app/features/patients/presentation/screens/circle_overview.dart';
import 'package:agecare_app/features/patients/presentation/screens/elder_home.dart';
import 'package:agecare_app/features/patients/presentation/screens/patient_workspace_screen.dart';
import 'package:agecare_app/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/reminder_fakes.dart';

class _Alarm implements HelpAlarmPort {
  _Alarm(this.events);
  final List<String> events;
  @override
  Future<bool> start() async {
    events.add('alarm');
    return true;
  }

  @override
  Future<void> stop() async => events.add('stop');
  @override
  Future<bool> dial() async {
    events.add('dial');
    return true;
  }
}

class _PushPort implements MobilePushPort {
  _PushPort(this.events);
  final List<String> events;
  final registration = StreamController<String>.broadcast();
  final messages = StreamController<PhoneNotice>.broadcast();
  final opened = StreamController<void>.broadcast();
  String current = 'first-device';
  Completer<String?>? pendingToken;
  Completer<void>? pendingDeletion;
  Object? deletionError;
  bool granted = true;

  @override
  Future<void> openNotificationSettings() async => events.add('settings');

  @override
  bool get supported => true;
  @override
  Future<bool> initialize() async => true;
  @override
  Future<bool> permission({required bool ask}) async {
    if (ask) events.add('permission');
    return granted;
  }

  @override
  Future<String?> token() async {
    final pending = pendingToken;
    return pending == null ? current : await pending.future;
  }

  @override
  Future<void> deleteToken() async {
    events.add('delete-local');
    await pendingDeletion?.future;
    final error = deletionError;
    if (error != null) throw error;
  }

  @override
  Stream<String> get refreshes => registration.stream;
  @override
  Stream<PhoneNotice> get foreground => messages.stream;
  @override
  Stream<void> get taps => opened.stream;
  @override
  Future<bool> openedInitially() async => true;
  @override
  Future<void> show(PhoneNotice notice) async =>
      events.add('show:${notice.category}');
  @override
  Future<void> clear() async => events.add('clear');
}

class _RestoringSession extends SessionController {
  final restore = Completer<SessionUser?>();

  @override
  Future<SessionUser?> build() => restore.future;
}

class _NetworkRestoringSession extends SessionController {
  final responses = <Future<SessionUser?> Function()>[];

  @override
  Future<SessionUser?> build() => responses.removeAt(0)();
}

class _NoExactStatus extends FakeReminderPort implements ExactReminderPort {
  @override
  Future<bool?> exactAllowed() async =>
      throw StateError('Estado no disponible');

  @override
  Future<bool?> requestExact() async => null;
}

void main() {
  testWidgets('el inicio muestra el bloqueo y reintenta el retiro remoto',
      (t) async {
    final events = <String>[];
    final port = _PushPort(events)..granted = false;
    String? saved = 'qa';
    var offline = true;
    MobilePush create() => MobilePush(
          port: port,
          config: () async {
            if (offline) throw ApiException.network();
            return true;
          },
          register: (token) async => events.add('register:$token'),
          unregister: () async {
            events.add('unregister');
            if (offline) throw ApiException.network();
          },
          readOwner: () async => saved,
          saveOwner: (value) async => saved = value,
          refreshInbox: () {},
        );
    final first = create();
    await first.bind('qa');
    expect(events, contains('unregister'));
    expect(first.active, false);
    expect(saved, isNotNull);
    first.dispose();

    final service = create();
    await service.bind('qa');
    await t.pumpWidget(ProviderScope(
      overrides: [
        caregiverContactsProvider.overrideWithValue((_, __) async => []),
        mobilePushProvider.overrideWith((_) => service)
      ],
      child: const MaterialApp(
          home: Scaffold(body: PhonePushSettings(onlyPrompt: true))),
    ));
    await t.pumpAndSettle();
    expect(find.textContaining('Avisos bloqueados'), findsOneWidget);
    expect(find.text('Abrir ajustes de notificaciones'), findsOneWidget);
    expect(find.text('Activados'), findsNothing);
    expect(find.text('Desactivar avisos'), findsNothing);
    await t.tap(find.text('Abrir ajustes de notificaciones').hitTestable());
    await t.pumpAndSettle();
    expect(events.last, 'settings');

    offline = false;
    port.granted = true;
    await service.bind('qa', refresh: true);
    await t.pumpAndSettle();
    expect(events.last, 'register:first-device');
    expect(events.lastIndexOf('unregister'), lessThan(events.length - 1));
    expect(service.active, true);
    expect(saved, 'qa');
  });

  test('servidor sin envío disponible no deja los avisos activos', () async {
    final events = <String>[];
    final service = MobilePush(
      port: _PushPort(events),
      config: () async => false,
      register: (_) async => events.add('register'),
      unregister: () async => events.add('unregister'),
      readOwner: () async => 'qa',
      saveOwner: (_) async =>
          fail('La disponibilidad no modifica la intención'),
      refreshInbox: () {},
    );
    addTearDown(service.dispose);
    await service.bind('qa');
    expect(service.active, false);
    expect(events, isEmpty);
  });
  test('un aviso en primer plano no espera a la red si la cuenta está guardada',
      () async {
    final events = <String>[];
    final port = _PushPort(events);
    final config = Completer<bool>();
    var offline = true;
    final service = MobilePush(
      port: port,
      config: () => offline ? config.future : Future.value(true),
      register: (token) async => events.add('register:$token'),
      unregister: () async {},
      readOwner: () async => 'qa',
      saveOwner: (_) async {},
      refreshInbox: () {},
    );
    addTearDown(service.dispose);
    final binding = service.bind('qa');
    try {
      await Future<void>.delayed(Duration.zero);
      port.messages.add(const PhoneNotice('help'));
      await Future<void>.delayed(Duration.zero);
      expect(events, ['show:help']);
    } finally {
      config.completeError(ApiException.network());
      await binding;
    }
    expect(service.active, false);
    expect(service.preferred, true);
    port.messages.add(const PhoneNotice('update'));
    await Future<void>.delayed(Duration.zero);
    expect(events, ['show:help', 'show:update']);
    offline = false;
    await service.bind('qa', refresh: true);
    expect(events.last, 'register:first-device');
  });
  testWidgets(
      'ayuda a 360 × 640 y al 200 % suena al confirmar y reintenta el mismo pedido',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 640);
    addTearDown(t.view.reset);
    final events = <String>[];
    final ids = <String>[];
    final first = Completer<int>();
    await t.pumpWidget(ProviderScope(
      overrides: [
        caregiverContactsProvider.overrideWithValue((_, __) async => []),
        helpAlarmPortProvider.overrideWithValue(_Alarm(events)),
        checkHelpProvider.overrideWithValue((_, __) async => null),
        sendHelpProvider.overrideWithValue((_, clientId) {
          ids.add(clientId);
          events.add('request');
          return ids.length == 1 ? first.future : Future.value(2);
        }),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(highContrast: true),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
            body: ElderHome(
          name: 'Elena de prueba',
          patientId: 'synthetic-circle',
          onDraft: (_) {},
          onSelect: (_) {},
          overview: const SizedBox.shrink(),
        )),
      ),
    ));
    await t.tap(find.text('Necesito ayuda'));
    await t.pumpAndSettle();
    expect(events, isEmpty);
    await t.tap(find.text('Activar alarma y avisar').hitTestable());
    await t.pumpAndSettle();
    expect(events, ['alarm', 'request']);
    expect(find.text('Enviando el aviso a tu círculo…'), findsOneWidget);
    await t.tap(find.text('Detener alarma').hitTestable());
    expect(events.last, 'stop');
    first.complete(0);
    await t.pumpAndSettle();
    final retry = find.text('Reintentar aviso');
    await t.scrollUntilVisible(retry, 140);
    await t.tap(retry.hitTestable());
    await t.pumpAndSettle();
    expect(ids, hasLength(2));
    expect(ids.first, ids.last);
    final accepted = find.textContaining('Aviso aceptado para 2 equipos');
    await t.scrollUntilVisible(accepted, -120);
    expect(accepted, findsOneWidget);
    final call = find.text('Llamar al 131');
    await t.tap(call.hitTestable());
    expect(events.last, 'dial');
    expect(t.takeException(), isNull);
  });

  testWidgets('la alarma se detiene sola al minuto', (t) async {
    final events = <String>[];
    await t.pumpWidget(ProviderScope(
      overrides: [
        caregiverContactsProvider.overrideWithValue((_, __) async => []),
        helpAlarmPortProvider.overrideWithValue(_Alarm(events)),
        sendHelpProvider.overrideWithValue((_, __) async => 0),
        checkHelpProvider.overrideWithValue((_, __) async => null),
      ],
      child: const MaterialApp(home: HelpAlarmScreen(patientId: 'synthetic')),
    ));
    await t.pump();
    expect(events, ['alarm']);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(events, ['alarm']);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump(const Duration(seconds: 59));
    expect(events, ['alarm']);
    await t.pump(const Duration(seconds: 1));
    expect(events, ['alarm', 'stop']);
  });

  testWidgets('ayuda advierte a los 10 s y permite reintentar a los 20 s',
      (t) async {
    final ids = <String>[];
    final first = Completer<int>();
    await t.pumpWidget(ProviderScope(
      overrides: [
        caregiverContactsProvider.overrideWithValue((_, __) async => []),
        helpAlarmPortProvider.overrideWithValue(_Alarm([])),
        checkHelpProvider.overrideWithValue((_, __) async => null),
        sendHelpProvider.overrideWithValue((_, id) {
          ids.add(id);
          return ids.length == 1 ? first.future : Future.value(2);
        }),
      ],
      child: const MaterialApp(home: HelpAlarmScreen(patientId: 'synthetic')),
    ));
    await t.pump(const Duration(seconds: 9));
    expect(find.text('Enviando el aviso a tu círculo…'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('Si es urgente, llama al 131'), findsOneWidget);
    expect(find.text('Reintentar aviso'), findsNothing);
    await t.pump(const Duration(seconds: 10));
    expect(
        find.textContaining('No pudimos confirmar el aviso'), findsOneWidget);
    await t.tap(find.text('Reintentar aviso').hitTestable());
    await t.pumpAndSettle();
    expect(ids, [ids.first, ids.first]);
    expect(find.textContaining('aceptado para 2 equipos'), findsOneWidget);
    first.complete(99);
    await t.pump();
    expect(find.textContaining('99 equipos'), findsNothing);
  });

  testWidgets(
      'un pedido sin equipos permite reintentar incluso si el estado anterior venció',
      (t) async {
    var sends = 0;
    await t.pumpWidget(ProviderScope(
      overrides: [
        caregiverContactsProvider.overrideWithValue((_, __) async => []),
        helpAlarmPortProvider.overrideWithValue(_Alarm([])),
        sendHelpProvider
            .overrideWithValue((_, __) async => ++sends == 1 ? 0 : 1),
        checkHelpProvider.overrideWithValue(
            (_, __) async => const HelpState('expired', null, 0, false)),
      ],
      child: const MaterialApp(home: HelpAlarmScreen(patientId: 'qa')),
    ));
    await t.pumpAndSettle();
    final retry = find.text('Reintentar aviso');
    expect(retry, findsOneWidget);
    await t.tap(retry.hitTestable());
    await t.pumpAndSettle();
    expect(sends, 2);
    expect(find.textContaining('Aviso aceptado para 1 equipo'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'un plazo vencido sin envío no corta la consulta tras aceptar el reintento',
      (t) async {
    var sends = 0;
    final response = Completer<HelpState>();
    await t.pumpWidget(ProviderScope(
      overrides: [
        caregiverContactsProvider.overrideWithValue((_, __) async => []),
        helpAlarmPortProvider.overrideWithValue(_Alarm([])),
        sendHelpProvider
            .overrideWithValue((_, __) async => ++sends == 1 ? 0 : 1),
        checkHelpProvider.overrideWithValue((_, __) async {
          if (sends == 1) {
            return HelpState('expired', null, 0, false,
                responseUntil:
                    DateTime.now().subtract(const Duration(minutes: 1)));
          }
          return response.future;
        }),
      ],
      child: const MaterialApp(home: HelpAlarmScreen(patientId: 'qa')),
    ));
    await t.pumpAndSettle();
    await t.tap(find.text('Reintentar aviso').hitTestable());
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 1));
    response.complete(const HelpState('attended', 'Cuenta QA', 1, false));
    await t.pumpAndSettle();
    expect(find.text('Cuenta QA va a atender.'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'la consulta de ayuda continúa después de dos minutos y termina a los quince',
      (t) async {
    var checks = 0;
    await t.pumpWidget(ProviderScope(
      overrides: [
        caregiverContactsProvider.overrideWithValue((_, __) async => []),
        helpAlarmPortProvider.overrideWithValue(_Alarm([])),
        sendHelpProvider.overrideWithValue((_, __) async => 1),
        checkHelpProvider.overrideWithValue((_, __) async {
          checks++;
          return const HelpState('pending', null, 1, false);
        }),
      ],
      child: const MaterialApp(home: HelpAlarmScreen(patientId: 'qa')),
    ));
    await t.pump();
    await t.pump(const Duration(seconds: 119));
    await t.pump();
    await t.pump(const Duration(seconds: 45));
    await t.pump();
    final before = checks;
    await t.pump(const Duration(seconds: 45));
    await t.pump();
    expect(checks, greaterThan(before));
    await t.pump(const Duration(minutes: 15));
    await t.pump();
    final finished = checks;
    await t.pump(const Duration(minutes: 1));
    expect(checks, finished);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'aceptado, fallo de red y respuesta confirmada son estados distintos',
      (t) async {
    var checks = 0;
    await t.pumpWidget(ProviderScope(
        overrides: [
          caregiverContactsProvider.overrideWithValue((_, __) async => []),
          helpAlarmPortProvider.overrideWithValue(_Alarm([])),
          sendHelpProvider.overrideWithValue((_, __) async => 1),
          checkHelpProvider.overrideWithValue((_, __) async {
            checks++;
            if (checks == 1) throw ApiException.network();
            return const HelpState('attended', 'Patricia', 1, false);
          }),
        ],
        child:
            const MaterialApp(home: HelpAlarmScreen(patientId: 'synthetic'))));
    await t.pump();
    expect(find.textContaining('Aviso aceptado para 1 equipo'), findsOneWidget);
    expect(find.text('Patricia va a atender.'), findsNothing);
    await t.pump(const Duration(seconds: 4));
    await t.pump();
    expect(find.text('Patricia va a atender.'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('el cierre no espera la cola ni registra un token tardío',
      (t) async {
    final events = <String>[];
    final port = _PushPort(events);
    final token = port.pendingToken = Completer<String?>();
    final service = MobilePush(
      port: port,
      config: () async => true,
      register: (token) async => events.add('register:$token'),
      unregister: () async => events.add('unregister'),
      readOwner: () async => 'old',
      saveOwner: (_) async {},
      refreshInbox: () {},
    );
    addTearDown(service.dispose);
    unawaited(service.bind('old'));
    await t.pump();
    unawaited(service.prepareLogout().then((_) => events.add('logout')));
    await t.pump(const Duration(seconds: 2));
    expect(events, contains('logout'));
    token.complete('stale-token');
    await t.pump();
    expect(events, isNot(contains('register:stale-token')));
    expect(events, isNot(contains('unregister')));
  });

  for (final logout in [false, true]) {
    test(
        'borrado sin red persiste y se reintenta sin sesión tras '
        '${logout ? 'salir' : 'desactivar'}', () async {
      final events = <String>[];
      final port = _PushPort(events)..deletionError = ApiException.network();
      String? saved;
      MobilePush service() => MobilePush(
            port: port,
            config: () async => true,
            register: (token) async => events.add('register:$token'),
            unregister: () async => throw ApiException.network(),
            readOwner: () async => saved,
            saveOwner: (value) async => saved = value,
            refreshInbox: () {},
          );
      final first = service();
      await first.bind('old');
      await first.enable();
      if (logout) {
        await first.prepareLogout();
      } else {
        await first.disable();
      }
      expect(events.where((event) => event == 'delete-local'), hasLength(1));
      expect(saved, isNotNull);
      expect(saved, isNot('old'));
      first.dispose();

      final restarted = service();
      addTearDown(restarted.dispose);
      await restarted.bind(null);
      expect(events.where((event) => event == 'delete-local'), hasLength(2));
      expect(saved, isNotNull);
      await restarted.bind('old');
      expect(restarted.active, false);
      expect(
          events.where((event) => event.startsWith('register:')), hasLength(1));
      port.deletionError = null;
      await restarted.bind(null, refresh: true);
      expect(events.where((event) => event == 'delete-local'), hasLength(4));
      expect(saved, isNull);
    });
  }

  test('activación explícita sustituye el borrado pendiente sin borrado tardío',
      () async {
    final events = <String>[];
    final port = _PushPort(events)..deletionError = ApiException.network();
    String? saved;
    final service = MobilePush(
      port: port,
      config: () async => true,
      register: (token) async => events.add('register:$token'),
      unregister: () async => throw ApiException.network(),
      readOwner: () async => saved,
      saveOwner: (value) async => saved = value,
      refreshInbox: () {},
    );
    addTearDown(service.dispose);
    await service.bind('old');
    await service.enable();
    await service.prepareLogout();
    await service.bind('new');
    expect(saved, isNotNull);
    expect(service.active, false);
    port.current = 'new-token';
    await Future.wait([service.enable(), service.bind('new', refresh: true)]);
    expect(saved, 'new');
    expect(service.active, true);
    expect(events.last, 'register:new-token');
    expect(events.where((event) => event == 'delete-local'), hasLength(2));
  });

  testWidgets('el borrado pedido espera a que se confirme que no hay sesión',
      (t) async {
    final events = <String>[];
    final port = _PushPort(events)..deletionError = ApiException.network();
    String? saved = 'old';
    MobilePush service() => MobilePush(
          port: port,
          config: () async => true,
          register: (_) async => events.add('register'),
          unregister: () async {},
          readOwner: () async => saved,
          saveOwner: (value) async => saved = value,
          refreshInbox: () {},
        );
    final previous = service();
    await previous.prepareLogout();
    previous.dispose();
    events.clear();
    final session = _RestoringSession();
    final router = GoRouter(
      initialLocation: '/loading',
      routes: [
        GoRoute(
            path: '/loading',
            builder: (_, __) => const Scaffold(body: Text('Restaurando'))),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(ProviderScope(
      overrides: [
        caregiverContactsProvider.overrideWithValue((_, __) async => []),
        sessionProvider.overrideWith(() => session),
        routerProvider.overrideWithValue(router),
        termsGateProvider.overrideWithValue(
            const AsyncData<TermsDecision>((pending: false, data: null))),
        mobilePushProvider.overrideWith((_) => service()),
      ],
      child: const AgeCareApp(),
    ));
    await t.pumpAndSettle();
    expect(find.text('Restaurando'), findsOneWidget);
    expect(events, isEmpty);
    expect(saved, isNotNull);
    port.deletionError = null;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(events, isEmpty);
    session.restore.complete(null);
    await t.pumpAndSettle();
    expect(events, ['delete-local']);
    expect(saved, isNull);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('opt-in sin red muestra la preferencia guardada y el reintento',
      (t) async {
    final reminders = ReminderService(
      port: _NoExactStatus(),
      store: MemoryReminders(),
      load: (_) async => throw ApiException.network(),
    );
    await reminders.bind('qa');
    await t.pumpWidget(ProviderScope(
      overrides: [
        caregiverContactsProvider.overrideWithValue((_, __) async => []),
        reminderServiceProvider.overrideWithValue(reminders)
      ],
      child: const MaterialApp(
          home: Scaffold(body: ReminderSettings('fictional'))),
    ));
    expect(find.text('Activar recordatorios'), findsNothing);
    await t.pumpAndSettle();
    await t.tap(find.text('Activar recordatorios').hitTestable());
    await t.pumpAndSettle();
    await t.tap(find.text('Continuar').hitTestable());
    await t.pumpAndSettle();
    expect(await reminders.enabled('fictional'), true);
    expect(find.text('Desactivar recordatorios'), findsOneWidget);
    expect(find.text('Recordatorios activados, pero aún no van a sonar.'),
        findsOneWidget);
    expect(find.textContaining('volver a la app'), findsOneWidget);
  });

  testWidgets('restauración sin red conserva el estado y reintenta al volver',
      (t) async {
    const user = SessionUser(
      id: 'qa',
      fullName: 'Cuenta QA',
      email: 'qa@example.invalid',
      profile: RoleType.family,
      emailVerified: false,
    );
    final session = _NetworkRestoringSession()
      ..responses.add(() async => throw ApiException.network())
      ..responses.add(() async => throw ApiException.timeout())
      ..responses.add(() async => user);
    final port = FakeReminderPort();
    final store = MemoryReminders();
    final now = DateTime.utc(2026, 11, 29);
    final reminders = ReminderService(
      port: port,
      store: store,
      now: () => now,
      load: (_) async => [
        {
          'scheduled_at': now.add(const Duration(hours: 1)).toIso8601String(),
          'status': 'pending',
          'can_log': true,
        },
      ],
    );
    await reminders.bind(user.id);
    await reminders.enable('circle');
    final alarms = Map.of(port.scheduled);
    String? saved = user.id;
    final pushEvents = <String>[];
    await t.pumpWidget(ProviderScope(
      overrides: [
        caregiverContactsProvider.overrideWithValue((_, __) async => []),
        sessionProvider.overrideWith(() => session),
        reminderServiceProvider.overrideWithValue(reminders),
        mobilePushProvider.overrideWith((_) => MobilePush(
              port: _PushPort(pushEvents),
              config: () async => true,
              register: (_) async => pushEvents.add('register'),
              unregister: () async => pushEvents.add('unregister'),
              readOwner: () async => saved,
              saveOwner: (value) async => saved = value,
              refreshInbox: () {},
            )),
      ],
      child: const AgeCareApp(),
    ));
    await t.pumpAndSettle();
    expect(
        find.textContaining('No pudimos comprobar tu sesión'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
    expect(port.scheduled, alarms);
    expect(await reminders.enabled('circle'), true);
    expect(saved, user.id);
    expect(pushEvents, isEmpty);

    await t.tap(find.text('Reintentar').hitTestable());
    await t.pumpAndSettle();
    expect(
        find.textContaining('No pudimos comprobar tu sesión'), findsOneWidget);
    expect(port.scheduled, alarms);
    expect(saved, user.id);

    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.textContaining('No pudimos comprobar tu sesión'), findsNothing);
    expect(port.scheduled, hasLength(1));
    expect(pushEvents, contains('register'));
    expect(saved, user.id);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('el control recupera el conteo real al cambiar de sección',
      (t) async {
    final port = FakeReminderPort();
    final store = MemoryReminders();
    final timestamp = DateTime.utc(2026, 11, 29, 8);
    final service = ReminderService(
      port: port,
      store: store,
      now: () => timestamp,
      load: (_) async => [],
      loadCareTimes: (_) async => [timestamp.add(const Duration(hours: 1))],
    );
    await service.bind('qa');
    await service.enable('circle');
    Future<void> mount(String section) async {
      await t.pumpWidget(ProviderScope(
        overrides: [
          caregiverContactsProvider.overrideWithValue((_, __) async => []),
          reminderServiceProvider.overrideWithValue(service)
        ],
        child: MaterialApp(
          home: Scaffold(body: ReminderSettings('circle', key: Key(section))),
        ),
      ));
      await t.pumpAndSettle();
    }

    await mount('agenda');
    expect(find.text('Recordatorios programados: 1.'), findsOneWidget);
    expect(find.text('Recordatorios activados'), findsOneWidget);
    expect(find.textContaining('no recibe recordatorios de medicamentos'),
        findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    port.scheduled.clear();
    await mount('medicamentos');
    expect(find.text('Recordatorios programados: 0.'), findsOneWidget);
    expect(find.textContaining('este período'), findsOneWidget);
    port.granted = false;
    await service.reconcileAll();
    await t.pumpAndSettle();
    expect(
        find.text('Recordatorios activados, pero no van a sonar sin permiso.'),
        findsOneWidget);
    expect(find.text('Recordatorios activados'), findsNothing);
    expect(find.text('Abrir ajustes de notificaciones'), findsOneWidget);
  });

  testWidgets(
      'el borrado nativo tardío impide registrar otro token hasta terminar',
      (t) async {
    final events = <String>[];
    final port = _PushPort(events);
    final deletion = port.pendingDeletion = Completer<void>();
    String? owner;
    final service = MobilePush(
      port: port,
      config: () async => true,
      register: (token) async => events.add('register:$token'),
      unregister: () async => events.add('unregister'),
      readOwner: () async => owner,
      saveOwner: (value) async => owner = value,
      refreshInbox: () {},
    );
    addTearDown(service.dispose);
    await service.bind('old');
    await service.enable();
    unawaited(service.prepareLogout().then((_) => events.add('logout')));
    await t.pump();
    expect(events, contains('delete-local'));
    await t.pump(const Duration(seconds: 2));
    expect(events, contains('logout'));
    expect(owner, isNotNull);
    expect(owner, isNot('old'));
    unawaited(service.bind('new'));
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    port.current = 'next-device';
    unawaited(service.enable());
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    expect(events, isNot(contains('register:next-device')));
    deletion.complete();
    await t.pump();
    await service.enable();
    expect(events.last, 'register:next-device');
    expect(events, isNot(contains('unregister')));
    expect(owner, 'new');
  });

  for (final role in [RoleType.elder, RoleType.family, RoleType.caregiver]) {
    testWidgets('el inicio ofrece avisos disponibles para ${role.name}',
        (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 640);
      addTearDown(t.view.reset);
      final events = <String>[];
      var available = false;
      String? owner;
      final service = MobilePush(
        port: _PushPort(events),
        config: () async => available,
        register: (token) async => events.add('register:$token'),
        unregister: () async {},
        readOwner: () async => owner,
        saveOwner: (value) async => owner = value,
        refreshInbox: () {},
      );
      await t.pumpWidget(ProviderScope(
        overrides: [
          caregiverContactsProvider.overrideWithValue((_, __) async => []),
          mobilePushProvider.overrideWith((_) => service),
          circleOverviewProvider('qa').overrideWith((_) async => {}),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(highContrast: true),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: CircleHome(
              patientId: 'qa',
              name: 'Elena QA',
              elder: role == RoleType.elder,
              family: role == RoleType.family,
              caregiver: role == RoleType.caregiver,
              showCaregivers: false,
              onSelect: (_) {},
            ),
          ),
        ),
      ));
      await service.bind('qa');
      await t.pumpAndSettle();
      final prompt = find.text('Activar avisos');
      expect(prompt, findsNothing);
      available = true;
      await service.bind('qa', refresh: true);
      await t.pumpAndSettle();
      expect(prompt, findsOneWidget);
      expect(events, isEmpty);
      await t.ensureVisible(prompt);
      await t.pumpAndSettle();
      await t.tap(prompt.hitTestable());
      await t.pumpAndSettle();
      expect(events, isEmpty);
      await t.tap(find.text('Continuar').hitTestable());
      await t.pumpAndSettle();
      expect(events, ['permission', 'register:first-device']);
      expect(prompt, findsNothing);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('toque en frío, repetido y con bandeja debajo conserva Atrás',
      (t) async {
    final session = _RestoringSession();
    final port = _PushPort([]);
    final router = GoRouter(
      initialLocation: '/loading',
      routes: [
        GoRoute(
            path: '/loading',
            builder: (_, __) => const Scaffold(body: Text('Restaurando'))),
        GoRoute(
            path: '/shell',
            builder: (_, __) => const Scaffold(body: Text('Inicio QA'))),
        GoRoute(
            path: '/notifications',
            builder: (_, __) => const Scaffold(body: Text('Bandeja QA'))),
        GoRoute(
            path: '/more',
            builder: (_, __) => const Scaffold(body: Text('Más QA'))),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(ProviderScope(
      overrides: [
        caregiverContactsProvider.overrideWithValue((_, __) async => []),
        sessionProvider.overrideWith(() => session),
        routerProvider.overrideWithValue(router),
        termsGateProvider.overrideWithValue(
            const AsyncData<TermsDecision>((pending: false, data: null))),
        noticesFeedProvider.overrideWith((_) async => {'items': []}),
        mobilePushProvider.overrideWith((_) => MobilePush(
              port: port,
              config: () async => true,
              register: (_) async {},
              unregister: () async {},
              readOwner: () async => null,
              saveOwner: (_) async {},
              refreshInbox: () {},
            )),
      ],
      child: const AgeCareApp(),
    ));
    await t.pumpAndSettle();
    expect(find.text('Restaurando'), findsOneWidget);
    session.restore.complete(const SessionUser(
        id: 'qa',
        fullName: 'QA',
        email: 'qa@example.invalid',
        profile: RoleType.family,
        emailVerified: true));
    await t.pumpAndSettle();
    expect(find.text('Bandeja QA'), findsNothing);
    router.go('/shell');
    await t.pumpAndSettle();
    expect(find.text('Bandeja QA'), findsOneWidget);
    port.opened.add(null);
    port.opened.add(null);
    await t.pumpAndSettle();
    unawaited(router.push<void>('/more'));
    await t.pumpAndSettle();
    expect(find.text('Más QA'), findsOneWidget);
    port.opened.add(null);
    await t.pumpAndSettle();
    expect(find.text('Bandeja QA'), findsOneWidget);
    router.pop();
    await t.pumpAndSettle();
    expect(find.text('Inicio QA'), findsOneWidget);
    expect(router.canPop(), false);
    await t.pumpWidget(const SizedBox.shrink());
  });

  test(
      'avisos opt-in, registro renovado, toque y anulación antes de borrar token',
      () async {
    final events = <String>[];
    final port = _PushPort(events);
    String? owner;
    final service = MobilePush(
      port: port,
      config: () async => true,
      register: (token) async => events.add('register:$token'),
      unregister: () async => events.add('unregister'),
      readOwner: () async => owner,
      saveOwner: (value) async => owner = value,
      refreshInbox: () => events.add('refresh-inbox'),
    );
    addTearDown(service.dispose);
    addTearDown(port.registration.close);
    addTearDown(port.messages.close);
    addTearDown(port.opened.close);
    await service.bind('fictional-owner');
    expect(service.pendingTap, true);
    expect(events, isEmpty);
    await service.enable();
    expect(service.active, true);
    expect(events, ['permission', 'register:first-device']);
    port.current = 'fresh-device';
    port.registration.add(port.current);
    port.messages.add(const PhoneNotice('help'));
    await Future<void>.delayed(Duration.zero);
    await service.bind('fictional-owner', refresh: true);
    expect(events,
        containsAll(['register:fresh-device', 'refresh-inbox', 'show:help']));
    await service.disable();
    expect(events.sublist(events.length - 3),
        ['unregister', 'delete-local', 'clear']);
    expect(service.active, false);
    expect(owner, isNull);
    await service.bind('next-owner');
    expect(service.active, false);
    events.clear();
    await service.disable();
    expect(events, ['clear']);
  });
}
