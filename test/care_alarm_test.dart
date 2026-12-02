import 'dart:async';

import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/core/reminders/care_alarm.dart';
import 'package:agecare_app/core/reminders/reminder_service.dart';
import 'package:agecare_app/core/reminders/reminder_sync_client.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/notifications/phone_setup_screen.dart';
import 'package:agecare_app/features/patients/domain/patient_model.dart';
import 'package:agecare_app/features/patients/presentation/providers/patients_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/reminder_fakes.dart';

class _Session extends SessionController {
  @override
  Future<SessionUser?> build() async => const SessionUser(
      id: 'qa',
      fullName: 'Cuenta ficticia',
      email: 'qa@example.invalid',
      profile: RoleType.elder,
      emailVerified: true);
}

class _Alarms extends FakeReminderPort
    implements CareAlarmPort, ExactReminderPort, ReminderPermissionSettings {
  final phases = <int, String>{};
  bool exact = true;
  bool channelAvailable = true;
  bool unreviewedEnabled = true;
  int settings = 0;
  int rearms = 0;
  final lostRequests = <int, DateTime>{};
  @override
  bool get supportsAlarm => true;
  @override
  Future<bool> allowed() async => granted && channelAvailable;
  @override
  Future<bool> unreviewedChannelEnabled() async => unreviewedEnabled;
  @override
  Future<bool> permission() => allowed();
  @override
  Future<Map<int, String>> alarmPhases() async => Map.of(phases);
  @override
  Future<void> rearmAlarms() async {
    rearms++;
    scheduled.addAll(lostRequests);
    lostRequests.clear();
  }

  @override
  Future<void> scheduleAlarm(int id, DateTime utc, {bool test = false}) async {
    await schedule(id, utc);
    phases[id] = 'scheduled';
  }

  @override
  Future<void> cancel(int id) async {
    await super.cancel(id);
    lostRequests.remove(id);
    phases.remove(id);
  }

  @override
  Future<void> cancelAll() async {
    await super.cancelAll();
    lostRequests.clear();
    phases.clear();
  }

  @override
  Future<bool?> exactAllowed() async => exact;
  @override
  Future<bool?> requestExact() async => exact;
  @override
  Future<void> openNotificationSettings() async {
    settings++;
  }
}

class _SyncStore implements ReminderSyncStore {
  ReminderSyncLease? value;

  @override
  Future<ReminderSyncLease?> read() async => value;

  @override
  Future<void> write(ReminderSyncLease? next) async => value = next;
}

class _SeparateContextLock {
  Future<void> _tail = Future.value();

  Future<T> run<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }
}

void main() {
  test(
      'el fondo conserva alarmas ante red y descarta una respuesta de otra cuenta',
      () async {
    final port = _Alarms();
    final store = MemoryReminders();
    final credential = _SyncStore();
    final lock = _SeparateContextLock();
    final now = DateTime.utc(2026, 11, 30, 10);
    final first = CareAlarmEntry(
        CareAlarmKind.activity, 'first', now.add(const Duration(minutes: 15)));
    final second = CareAlarmEntry(
        CareAlarmKind.activity, 'second', now.add(const Duration(minutes: 25)));
    ReminderService open() => ReminderService(
          port: port,
          store: store,
          syncStore: credential,
          lock: lock.run,
          now: () => now,
          load: (_) async => [],
          loadEntries: (circle, _) async =>
              (entries: [circle == 'old' ? first : second], medications: false),
        );
    final foreground = open(), worker = open();
    addTearDown(foreground.dispose);
    addTearDown(worker.dispose);
    await foreground.bind('old-user');
    await foreground.enable('old');
    credential.value = (
      owner: 'old-user',
      token: 'fixture',
      expires: now.add(const Duration(days: 1))
    );
    final original = Map.of(port.scheduled);
    final saved = await store.read();
    expect(
        await worker
            .syncInBackground((_, __) async => throw ApiException.network()),
        isFalse);
    expect(await store.read(), saved);
    expect(port.scheduled, original);

    final loading = Completer<void>();
    final result = Completer<ReminderSyncCalendar>();
    final stale = worker.syncInBackground((token, tracked) {
      expect(token, 'fixture');
      expect(tracked, {
        'old': ['first']
      });
      loading.complete();
      return result.future;
    });
    await loading.future;
    await foreground.bind('new-user');
    await foreground.enable('new');
    expect(credential.value, isNull);
    result.complete((
      feeds: {
        'old': (entries: [first], medications: false)
      },
      unavailable: <String>{}
    ));
    expect(await stale, isTrue);
    expect(port.scheduled.values, [second.at]);
    expect(await foreground.enabled('old'), isFalse);
    expect(await foreground.enabled('new'), isTrue);
  });

  test(
      'dos trabajos no sobrescriben un calendario nuevo y un rechazo confirmado retira lo armado',
      () async {
    final port = _Alarms(),
        store = MemoryReminders(),
        credential = _SyncStore();
    final lock = _SeparateContextLock();
    final now = DateTime.utc(2026, 11, 30, 10);
    CareAlarmEntry item(String id, int minute) => CareAlarmEntry(
        CareAlarmKind.activity, id, now.add(Duration(minutes: minute)));
    ReminderService open() => ReminderService(
          port: port,
          store: store,
          syncStore: credential,
          lock: lock.run,
          now: () => now,
          load: (_) async => [],
          loadEntries: (_, __) async =>
              (entries: [item('original', 10)], medications: false),
        );
    final foreground = open(), first = open(), second = open();
    for (final service in [foreground, first, second]) {
      addTearDown(service.dispose);
    }
    await foreground.bind('owner');
    await foreground.enable('circle');
    credential.value = (
      owner: 'owner',
      token: 'fixture',
      expires: now.add(const Duration(days: 1))
    );
    final received = Completer<void>();
    final original = Completer<ReminderSyncCalendar>();
    final pending = first.syncInBackground((_, __) {
      received.complete();
      return original.future;
    });
    await received.future;
    ReminderSyncCalendar response(CareAlarmEntry entry) => (
          feeds: {
            'circle': (entries: [entry], medications: false)
          },
          unavailable: <String>{}
        );
    expect(
        await second
            .syncInBackground((_, __) async => response(item('new', 20))),
        isTrue);
    original.complete(response(item('late', 30)));
    expect(await pending, isFalse);
    expect(port.scheduled.values, [item('new', 20).at]);
    expect((await foreground.status('circle')).lastUpdated, now);
    expect(
        await first.syncInBackground(
            (_, __) async => throw const ReminderSyncRejected(expired: false)),
        isTrue);
    expect(credential.value, isNull);
    expect(port.scheduled, isEmpty);
    expect(await foreground.enabled('circle'), isTrue);
  });

  test('una agenda ajena o malformada no se interpreta como calendario vacío',
      () {
    expect(
        () => decodeReminderCalendar(
            {'circles': {}, 'unavailable': []}, {'circle'}),
        throwsFormatException);
    expect(
        () => decodeReminderCalendar({
              'circles': {
                'circle': {'entries': []}
              },
              'unavailable': []
            }, {
              'circle'
            }),
        throwsA(isA<TypeError>()));
  });
  test('al volver sin red se rearma una pospuesta perdida con su nueva hora',
      () async {
    final port = _Alarms();
    final now = DateTime.utc(2026, 11, 29, 9);
    final due = now.add(const Duration(minutes: 2));
    var online = true;
    final service = ReminderService(
      port: port,
      store: MemoryReminders(),
      load: (_) async => [],
      now: () => now,
      loadEntries: (_, __) async {
        if (!online) throw ApiException.network();
        return (
          entries: [CareAlarmEntry(CareAlarmKind.activity, 'one', due)],
          medications: false
        );
      },
    );
    addTearDown(service.dispose);
    await service.bind('qa');
    await service.enable('circle');
    final id = port.scheduled.keys.single;
    final snooze = due.add(const Duration(minutes: 10));
    port.phases[id] = 'snoozed';
    port.scheduled.remove(id);
    port.lostRequests[id] = snooze;
    expect((await service.status('circle')).scheduled, 0);
    online = false;
    await service.reconcileAll();
    expect(port.scheduled, {id: snooze});
    expect(port.phases[id], 'snoozed');
    expect((await service.status('circle')).scheduled, 1);
  });
  test('el cupo nativo conserva las citas más próximas', () async {
    final port = _Alarms();
    final now = DateTime.utc(2026, 11, 29, 9);
    final service = ReminderService(
      port: port,
      store: MemoryReminders(),
      load: (_) async => [],
      now: () => now,
      loadEntries: (patient, _) async => (
        entries: [
          if (patient == 'near')
            CareAlarmEntry(CareAlarmKind.activity, 'earlier',
                now.add(const Duration(seconds: 30)))
          else
            for (var i = 1; i <= 60; i++)
              CareAlarmEntry(CareAlarmKind.activity, 'later-$i',
                  now.add(Duration(minutes: i))),
        ],
        medications: false,
      ),
    );
    addTearDown(service.dispose);
    await service.bind('qa');
    await service.enable('later');
    final previous = port.phases.keys.toList();
    await service.enable('near');
    expect(port.phases, hasLength(60));
    expect(port.phases.keys, containsAll(previous.take(59)));
    expect(port.phases.keys, isNot(contains(previous.last)));
    expect(
        port.scheduled.values, contains(now.add(const Duration(seconds: 30))));
  });

  testWidgets('omitir la preparación conserva el acceso y la elección',
      (t) async {
    FlutterSecureStorage.setMockInitialValues({});
    final service = ReminderService(
      port: _Alarms(),
      store: MemoryReminders(),
      load: (_) async => [],
    );
    addTearDown(service.dispose);
    await service.bind('qa');
    Future<void> mount() async {
      await t.pumpWidget(ProviderScope(
        overrides: [
          sessionProvider.overrideWith(_Session.new),
          reminderServiceProvider.overrideWithValue(service),
        ],
        child: const MaterialApp(home: Scaffold(body: PhoneNoticeSummary())),
      ));
      await t.pumpAndSettle();
    }

    await mount();
    expect(find.text('Preparar este teléfono'), findsOneWidget);
    await t.tap(find.text('Omitir por ahora').hitTestable());
    await t.pumpAndSettle();
    expect(find.text('Ver estado de avisos'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    await mount();
    expect(find.text('Preparar este teléfono'), findsNothing);
    expect(find.text('Estado de avisos'), findsOneWidget);
  });

  test('posponer y volver conserva alarmas válidas y retira las finalizadas',
      () async {
    final port = _Alarms();
    final store = MemoryReminders();
    var clock = DateTime.utc(2026, 11, 29, 9);
    final due = clock.add(const Duration(minutes: 1));
    final activity = CareAlarmEntry(CareAlarmKind.activity, 'activity', due);
    final dose = CareAlarmEntry(CareAlarmKind.dose, 'dose', due);
    var items = [activity, dose];
    var offline = false;
    List<String>? watched;
    ReminderService open() => ReminderService(
          port: port,
          store: store,
          now: () => clock,
          load: (_) async => [],
          loadEntries: (_, tracked) async {
            watched = tracked;
            if (offline) throw ApiException.network();
            return (entries: items, medications: true);
          },
        );
    final first = open();
    addTearDown(first.dispose);
    await first.bind('qa');
    await first.enable('circle');
    final ids = port.phases.keys.toList();
    expect(ids, hasLength(2));
    expect(
        (await first.target(ids.last, 'qa'))?.entry.kind, CareAlarmKind.dose);
    expect(await first.target(ids.last, 'other'), isNull);
    for (final id in ids) {
      port.phases[id] = 'snoozed';
      port.scheduled[id] = due.add(const Duration(minutes: 10));
    }
    await first.testAlarm();
    clock = due.add(const Duration(minutes: 2));
    final reopened = open();
    addTearDown(reopened.dispose);
    await reopened.bind('qa');
    offline = true;
    await reopened.reconcileAll();
    expect(
        port.phases.keys, unorderedEquals([...ids, AndroidCareAlarms.testId]));
    offline = false;
    await reopened.reconcileAll();
    expect(watched, unorderedEquals(['activity', 'dose']));
    expect(port.phases[ids.first], 'snoozed');
    expect(port.phases[ids.last], 'snoozed');
    items = [];
    await reopened.reconcileAll();
    expect(port.phases.keys, [AndroidCareAlarms.testId]);
    await reopened.disable('circle');
    expect(port.phases, isEmpty);
    await reopened.testAlarm();
    await reopened.bind('second');
    expect(port.phases, isEmpty);
  });

  testWidgets('el canal sin revisar bloqueado avisa sin desactivar la alarma',
      (t) async {
    final port = _Alarms()..unreviewedEnabled = false;
    final service = ReminderService(
      port: port,
      store: MemoryReminders(),
      load: (_) async => [],
    );
    addTearDown(service.dispose);
    await service.bind('qa');
    await t.pumpWidget(ProviderScope(
      overrides: [
        sessionProvider.overrideWith(_Session.new),
        reminderServiceProvider.overrideWithValue(service),
        myPatientsProvider.overrideWith((_) async => []),
      ],
      child: const MaterialApp(home: PhoneSetupScreen()),
    ));
    await t.pumpAndSettle();

    const warning =
        'Si una alarma queda sin atender, este teléfono no mostrará un aviso sin revisar.';
    expect(find.text(warning), findsOneWidget);
    expect(find.text('Permitir notificaciones'), findsNothing);
    final testButton = find.widgetWithText(FilledButton, 'Probar alarma');
    await t.scrollUntilVisible(testButton, 120);
    expect(t.widget<FilledButton>(testButton).onPressed, isNotNull);

    port.unreviewedEnabled = true;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text(warning), findsNothing);
    expect(t.widget<FilledButton>(testButton).onPressed, isNotNull);
  });

  testWidgets('preparación a 200 % indica permisos y precisión pendientes',
      (t) async {
    FlutterSecureStorage.setMockInitialValues({});
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 640);
    addTearDown(t.view.reset);
    final port = _Alarms()
      ..granted = false
      ..exact = false;
    final service = ReminderService(
        port: port, store: MemoryReminders(), load: (_) async => []);
    addTearDown(service.dispose);
    await service.bind('qa');
    await t.pumpWidget(ProviderScope(
      overrides: [
        sessionProvider.overrideWith(_Session.new),
        reminderServiceProvider.overrideWithValue(service),
        myPatientsProvider.overrideWith((_) async => [
              PatientModel.fromJson({
                'id': 'circle',
                'patient_id': 'circle',
                'full_name': 'Círculo QA',
                'role': 'elder'
              }),
            ]),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: const PhoneSetupScreen(initialPatient: 'circle'),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('Preparar este teléfono'), findsOneWidget);
    final permission =
        find.widgetWithText(OutlinedButton, 'Permitir notificaciones');
    await t.scrollUntilVisible(permission, 120);
    await t.pumpAndSettle();
    expect(permission.hitTestable(), findsOneWidget,
        reason: 'Botón ${t.getRect(permission)} en la vista 360 × 640.');
    await t.tap(permission.hitTestable());
    await t.pumpAndSettle();
    expect(port.settings, 1);
    port.granted = true;
    port.channelAvailable = false;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('Permitir notificaciones'), findsOneWidget);
    port.channelAvailable = true;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('Permitir notificaciones'), findsNothing);
    await t.scrollUntilVisible(find.text('Permitir hora exacta'), 160);
    expect(find.text('Las alarmas pueden atrasarse y sonar una sola vez.'),
        findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
