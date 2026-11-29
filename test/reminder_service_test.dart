import 'dart:async';
import 'dart:convert';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/core/reminders/reminder_service.dart';
import 'support/reminder_fakes.dart';

class _IntermittentReminders extends MemoryReminders {
  bool failRead = false;

  @override
  Future<String?> read() async {
    if (failRead) throw StateError('Almacenamiento ocupado');
    return super.read();
  }
}

void main() {
  test('metadatos corruptos retiran avisos y recuperan estado seguro',
      () async {
    final port = FakeReminderPort(),
        store = MemoryReminders()..value = '{broken';
    port.scheduled[1000] = DateTime.utc(2026, 11, 5);
    final service =
        ReminderService(port: port, store: store, load: (_) async => []);
    await service.bind('qa');
    expect(port.scheduled, isEmpty);
    expect(await service.enabled('circle'), false);
    expect(jsonDecode(store.value!)['owner'], 'qa');
  });
  final now = DateTime.utc(2026, 11, 5, 12);
  List<Map<String, dynamic>> rows(int n) => [
        for (int i = 0; i < n; i++)
          {
            'status': 'pending',
            'can_log': true,
            'scheduled_at': now.add(Duration(minutes: i + 1)).toIso8601String(),
            'name': 'DATO_SENSIBLE_NO_GUARDAR'
          }
      ];
  test(
      'solo programa pendientes autorizadas de las próximas 24h sin datos clínicos en preferencias',
      () async {
    final port = FakeReminderPort(), store = MemoryReminders();
    final service = ReminderService(
        port: port,
        store: store,
        now: () => now,
        load: (_) async => [
              ...rows(2),
              {
                'status': 'taken',
                'can_log': true,
                'scheduled_at':
                    now.add(const Duration(hours: 1)).toIso8601String()
              },
              {
                'status': 'pending',
                'can_log': false,
                'scheduled_at':
                    now.add(const Duration(hours: 1)).toIso8601String()
              },
              {
                'status': 'pending',
                'can_log': true,
                'scheduled_at':
                    now.add(const Duration(hours: 25)).toIso8601String()
              }
            ]);
    await service.bind('a');
    final r = await service.enable('circle');
    expect(r.scheduled, 2);
    expect(port.scheduled, hasLength(2));
    expect(store.value, isNot(contains('DATO_SENSIBLE')));
    await service.disable('circle');
    expect(port.scheduled, isEmpty);
  });
  test('límite de 60 avisos se aplica globalmente, no por círculo', () async {
    final port = FakeReminderPort();
    final service = ReminderService(
        port: port,
        store: MemoryReminders(),
        now: () => now,
        load: (_) async => rows(40));
    await service.bind('a');
    expect((await service.enable('one')).scheduled, 40);
    final r = await service.enable('two');
    expect(r.scheduled, 30);
    expect(r.available, 40);
    expect(port.scheduled, hasLength(60));
  });
  test('programa agenda y control aunque el perfil no pueda registrar tomas',
      () async {
    final port = FakeReminderPort();
    final near = now.add(const Duration(hours: 1));
    final control = now.add(const Duration(days: 6));
    final service = ReminderService(
      port: port,
      store: MemoryReminders(),
      now: () => now,
      load: (_) async => [],
      loadCareTimes: (_) async =>
          [control, near, now.add(const Duration(days: 8))],
    );
    await service.bind('qa');
    expect((await service.enable('circle')).scheduled, 2);
    expect(port.scheduled.values, [near, control]);
  });
  test('permiso revocado retira alarmas, conserva preferencia y reprograma',
      () async {
    final port = FakeReminderPort();
    final s = ReminderService(
        port: port,
        store: MemoryReminders(),
        now: () => now,
        load: (_) async => rows(2));
    await s.bind('a');
    await s.enable('one');
    port.granted = false;
    expect((await s.reconcile('one'))!.permitted, false);
    expect(port.scheduled, isEmpty);
    expect(await s.enabled('one'), true);
    port.granted = true;
    await s.reconcileAll();
    expect(port.scheduled, hasLength(2));
  });

  test('leer la preferencia no espera una actualización de red lenta',
      () async {
    final response = Completer<List<Map<String, dynamic>>>();
    var slow = false;
    final service = ReminderService(
      port: FakeReminderPort(),
      store: MemoryReminders(),
      now: () => now,
      load: (_) => slow ? response.future : Future.value(rows(1)),
    );
    await service.bind('qa');
    await service.enable('one');
    slow = true;
    final updating = service.reconcileAll();
    try {
      await Future<void>.delayed(Duration.zero);
      expect(await service.enabled('one').timeout(const Duration(seconds: 1)),
          true);
    } finally {
      response.complete(rows(1));
      await updating;
    }
  });

  test(
      'al reiniciar solo conserva alarmas referenciadas y cuenta las pendientes',
      () async {
    final port = FakeReminderPort(), store = MemoryReminders();
    ReminderService open() => ReminderService(
          port: port,
          store: store,
          now: () => now,
          load: (_) async => rows(2),
        );
    final first = open();
    await first.bind('qa');
    await first.enable('one');
    final originalIds = port.scheduled.keys.toList();
    port.scheduled.remove(originalIds.first);
    port.scheduled[9000] = now.add(const Duration(hours: 1));
    final restarted = open();
    await restarted.bind('qa');
    expect(port.scheduled.keys, [originalIds.last]);
    final status = await restarted.status('one');
    expect(status.enabled, true);
    expect(status.permitted, true);
    expect(status.scheduled, 1);
    await restarted.bind('different');
    expect(port.scheduled, isEmpty);
    expect((await restarted.status('one')).enabled, false);
  });
  test(
      'cambio de cuenta y cierre de sesión limpian avisos del usuario anterior',
      () async {
    final port = FakeReminderPort(), store = MemoryReminders();
    final s = ReminderService(
        port: port, store: store, now: () => now, load: (_) async => rows(1));
    await s.bind('a');
    await s.enable('one');
    await s.bind('b');
    expect(port.scheduled, isEmpty);
    expect(jsonDecode(store.value!)['owner'], 'b');
    await s.enable('two');
    await s.bind(null);
    expect(port.scheduled, isEmpty);
    expect(await s.enabled('two'), false);
  });
  test('al volver reintenta el cambio de cuenta si falló el almacenamiento',
      () async {
    final port = FakeReminderPort(), store = _IntermittentReminders();
    final service = ReminderService(
        port: port, store: store, now: () => now, load: (_) async => rows(1));
    await service.bind('old');
    await service.enable('one');

    store.failRead = true;
    await expectLater(service.bind('new'), throwsStateError);
    expect(port.scheduled, hasLength(1));

    store.failRead = false;
    await service.bind('new');
    await service.reconcileAll();
    expect(port.scheduled, isEmpty);
    expect(jsonDecode(store.value!)['owner'], 'new');
  });
  test(
      'fallo parcial limpia reservas, conserva la preferencia y permite reprogramar',
      () async {
    final port = FakeReminderPort()..failAt = 2;
    final s = ReminderService(
        port: port,
        store: MemoryReminders(),
        now: () => now,
        load: (_) async => rows(3));
    await s.bind('a');
    await expectLater(s.enable('one'), throwsStateError);
    expect(port.scheduled, isEmpty);
    final restored = ReminderService(
        port: port, store: s.store, now: () => now, load: (_) async => rows(3));
    await restored.bind('a');
    expect(await restored.enabled('one'), true);
    await restored.reconcileAll();
    expect(port.scheduled, hasLength(3));
  });
  test(
      'logout durante consulta impide que una respuesta tardía programe avisos',
      () async {
    final response = Completer<List<Map<String, dynamic>>>();
    final port = FakeReminderPort();
    final s = ReminderService(
        port: port,
        store: MemoryReminders(),
        now: () => now,
        load: (_) => response.future);
    await s.bind('a');
    final enabling = s.enable('one');
    await Future<void>.delayed(Duration.zero);
    final logout = s.bind(null);
    response.complete(rows(3));
    expect((await enabling).permitted, false);
    await logout;
    expect(port.scheduled, isEmpty);
  });
  test('fallo transitorio al revalidar conserva las alarmas y la preferencia',
      () async {
    bool error = false;
    final port = FakeReminderPort();
    final s = ReminderService(
        port: port,
        store: MemoryReminders(),
        now: () => now,
        load: (_) async {
          if (error) throw StateError('Sin conexión');
          return rows(1);
        });
    await s.bind('a');
    await s.enable('one');
    final before = Map.of(port.scheduled);
    error = true;
    await expectLater(s.reconcile('one'), throwsStateError);
    expect(port.scheduled, before);
    expect(await s.enabled('one'), true);
  });

  test('inicio sin red y activación de otro círculo reservan el cupo existente',
      () async {
    final port = FakeReminderPort(), store = MemoryReminders();
    var offline = false;
    ReminderService service() => ReminderService(
          port: port,
          store: store,
          now: () => now,
          load: (patient) async {
            if (offline && patient == 'one') throw ApiException.network();
            return rows(40);
          },
        );
    final original = service();
    await original.bind('a');
    await original.enable('one');
    final before = Map.of(port.scheduled);
    offline = true;
    final restarted = service();
    await restarted.bind('a');
    await restarted.reconcileAll();
    expect(port.scheduled, before);
    expect(await restarted.enabled('one'), true);
    expect((await restarted.enable('two')).scheduled, 20);
    expect(port.scheduled, hasLength(60));
    for (final entry in before.entries) {
      expect(port.scheduled[entry.key], entry.value);
    }
    offline = false;
    await restarted.reconcileAll();
    expect(port.scheduled, hasLength(60));
  });

  test('activar otro círculo conserva el cupo si la consulta previa falla',
      () async {
    final port = FakeReminderPort();
    var unavailable = false;
    final service = ReminderService(
      port: port,
      store: MemoryReminders(),
      now: () => now,
      load: (patient) async {
        if (unavailable && patient == 'one') throw ApiException.timeout();
        return rows(40);
      },
    );
    await service.bind('a');
    await service.enable('one');
    final before = Map.of(port.scheduled);
    unavailable = true;
    expect((await service.enable('two')).scheduled, 20);
    expect(port.scheduled, hasLength(60));
    expect(port.scheduled.keys, containsAll(before.keys));
  });

  for (final status in [401, 403, 404, 503]) {
    test('reconciliación de ambas fuentes con HTTP $status', () async {
      final port = FakeReminderPort();
      var error = false;
      Future<List<T>> check<T>(List<T> result) async {
        if (error) {
          throw ApiException(statusCode: status, code: 'QA', message: 'QA');
        }
        return result;
      }

      final service = ReminderService(
        port: port,
        store: MemoryReminders(),
        now: () => now,
        load: (_) => check(rows(1)),
        loadCareTimes: (_) => check([now.add(const Duration(hours: 1))]),
      );
      await service.bind('qa');
      await service.enable('circle');
      final before = Map.of(port.scheduled);
      error = true;
      await service.reconcileAll();
      final retryable = status == 401 || status == 503;
      expect(await service.enabled('circle'), retryable);
      expect(port.scheduled, retryable ? before : isEmpty);
      if (status == 401) {
        await service.bind(null);
        expect(port.scheduled, isEmpty);
        expect(await service.enabled('circle'), false);
      }
    });
  }

  test('una fuente sin acceso permite agendar la otra', () async {
    final port = FakeReminderPort();
    final near = now.add(const Duration(hours: 1));
    final service = ReminderService(
      port: port,
      store: MemoryReminders(),
      now: () => now,
      load: (_) async =>
          throw const ApiException(statusCode: 403, code: 'QA', message: 'QA'),
      loadCareTimes: (_) async => [near],
    );
    await service.bind('qa');
    expect((await service.enable('circle')).scheduled, 1);
    expect(port.scheduled.values, [near]);
  });

  test('respuesta inválida conserva los recordatorios del círculo', () async {
    final port = FakeReminderPort();
    var invalid = false;
    final service = ReminderService(
      port: port,
      store: MemoryReminders(),
      now: () => now,
      load: (_) async => invalid
          ? [
              {'status': 'pending'}
            ]
          : rows(2),
    );
    await service.bind('qa');
    await service.enable('circle');
    final before = Map.of(port.scheduled);
    invalid = true;
    await service.reconcileAll();
    expect(port.scheduled, before);
    expect(await service.enabled('circle'), true);
  });

  test('al arrancar se recupera la preferencia de una reserva interrumpida',
      () async {
    final time = now.add(const Duration(hours: 1));
    final port = FakeReminderPort()..scheduled[1000] = time;
    final store = MemoryReminders()
      ..value = jsonEncode({
        'owner': 'qa',
        'next': 1002,
        'circles': {
          'circle': {
            'active': false,
            'ids': [1000, 1001]
          },
        },
      });
    final service = ReminderService(
        port: port,
        store: store,
        now: () => now,
        load: (_) async => throw ApiException.timeout());
    await service.bind('qa');
    await service.reconcileAll();
    expect(port.scheduled, {1000: time});
    expect(await service.enabled('circle'), true);
  });
}
