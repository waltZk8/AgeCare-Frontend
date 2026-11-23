import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/core/reminders/reminder_service.dart';
import 'support/reminder_fakes.dart';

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
    expect(r.scheduled, 20);
    expect(r.available, 40);
    expect(port.scheduled, hasLength(60));
  });
  test('permiso revocado retira avisos programados y no mantiene estado activo',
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
    expect(await s.enabled('one'), false);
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
  test('fallo parcial cancela también los identificadores reservados',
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
    expect(await s.enabled('one'), false);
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
  test('fallo al revalidar permisos cancela avisos anteriores', () async {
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
    error = true;
    await expectLater(s.reconcile('one'), throwsStateError);
    expect(port.scheduled, isEmpty);
    expect(await s.enabled('one'), false);
  });
}
