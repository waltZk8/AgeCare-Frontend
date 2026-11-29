import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import '../network/api_client.dart';
import '../network/api_exception.dart';
import '../providers/core_providers.dart';
import '../storage/device_storage.dart';
import '../utils/civil_date.dart';
import 'local_notices.dart';

abstract interface class ReminderPort {
  Future<bool> permission();
  Future<bool> allowed();
  Future<void> schedule(int id, DateTime utc);
  Future<void> cancel(int id);
  Future<void> cancelAll();
  Future<void> probe();
  Future<int> activeCount();
  Future<Set<int>> pendingIds();
}

abstract interface class ReminderStore {
  Future<String?> read();
  Future<void> write(String value);
}

abstract interface class ExactReminderPort {
  Future<bool?> exactAllowed();
  Future<bool?> requestExact();
}

abstract interface class ReminderPermissionSettings {
  Future<void> openNotificationSettings();
}

class SecureReminderStore implements ReminderStore {
  final _storage = deviceStorage;
  @override
  Future<String?> read() => _storage.read(key: 'agecare_review_reminders_v1');
  @override
  Future<void> write(String value) =>
      _storage.write(key: 'agecare_review_reminders_v1', value: value);
}

class NativeReminderPort
    implements ReminderPort, ExactReminderPort, ReminderPermissionSettings {
  NativeReminderPort(this.local);
  final LocalNotices local;
  FlutterLocalNotificationsPlugin get plugin => local.plugin;
  bool get supported => local.supported;
  Future<void> init() => local.init();
  static const details = NotificationDetails(
      android: AndroidNotificationDetails(
          'agecare_review', 'Revisión de agenda',
          channelDescription: 'Avisos locales para revisar la agenda vigente.',
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.private),
      iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true));
  @override
  Future<bool> permission() async {
    if (!supported) return false;
    await init();
    if (defaultTargetPlatform == TargetPlatform.android) {
      return await plugin
              .resolvePlatformSpecificImplementation<
                  AndroidFlutterLocalNotificationsPlugin>()
              ?.requestNotificationsPermission() ??
          false;
    }
    return await plugin
            .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin>()
            ?.requestPermissions(alert: true, sound: true, badge: false) ??
        false;
  }

  @override
  Future<bool> allowed() async {
    if (!supported) return false;
    await init();
    if (defaultTargetPlatform == TargetPlatform.android) {
      return await plugin
              .resolvePlatformSpecificImplementation<
                  AndroidFlutterLocalNotificationsPlugin>()
              ?.areNotificationsEnabled() ??
          false;
    }
    final status = await plugin
        .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>()
        ?.checkPermissions();
    return status?.isEnabled ?? false;
  }

  @override
  Future<void> schedule(int id, DateTime utc) async {
    await init();
    if (!supported) return;
    Future<void> scheduleMode(AndroidScheduleMode mode) => plugin.zonedSchedule(
        id: id,
        title: 'AgeCare: revisa la agenda',
        body:
            'Tienes un recordatorio de cuidado. Abre AgeCare para revisar la agenda.',
        scheduledDate: tz.TZDateTime.from(utc, tz.UTC),
        notificationDetails: details,
        androidScheduleMode: mode);
    if (await exactAllowed() == true) {
      try {
        await scheduleMode(AndroidScheduleMode.exactAllowWhileIdle);
        return;
      } on PlatformException catch (error) {
        if (error.code != 'exact_alarms_not_permitted') rethrow;
      }
    }
    await scheduleMode(AndroidScheduleMode.inexactAllowWhileIdle);
  }

  @override
  Future<bool?> exactAllowed() async {
    if (!local.android) return null;
    await init();
    return await local.androidPlugin?.canScheduleExactNotifications() ?? false;
  }

  @override
  Future<bool?> requestExact() async {
    if (!local.android) return null;
    await init();
    return await local.androidPlugin?.requestExactAlarmsPermission() ?? false;
  }

  @override
  Future<void> cancel(int id) async {
    await init();
    if (supported) await plugin.cancel(id: id);
  }

  @override
  Future<void> cancelAll() async {
    await init();
    if (!supported) return;
    for (final request in await plugin.pendingNotificationRequests()) {
      if (request.id >= 1000) await plugin.cancel(id: request.id);
    }
    for (final notice in await plugin.getActiveNotifications()) {
      final id = notice.id;
      if (id != null &&
          (local.android
              ? notice.channelId == 'agecare_review'
              : id == 1 || id >= 1000)) {
        await plugin.cancel(id: id, tag: notice.tag);
      }
    }
  }

  @override
  Future<Set<int>> pendingIds() async {
    await init();
    if (!supported) return {};
    return {
      for (final request in await plugin.pendingNotificationRequests())
        if (request.id >= 1000) request.id,
    };
  }

  @override
  Future<void> openNotificationSettings() async {
    await init();
    if (await plugin.openAppNotificationSettings() != true) {
      throw StateError('No pudimos abrir los ajustes de avisos.');
    }
  }

  @override
  Future<void> probe() async {
    await init();
    if (supported) {
      await plugin.show(
          id: 1,
          title: 'AgeCare: aviso de prueba',
          body:
              'Esta es una prueba local de notificaciones, sin datos de salud.',
          notificationDetails: details);
    }
  }

  @override
  Future<int> activeCount() async {
    await init();
    return supported ? (await plugin.getActiveNotifications()).length : 0;
  }
}

class ReminderResult {
  final int scheduled, available;
  final bool permitted;
  final bool? exact;
  const ReminderResult(this.scheduled, this.available, this.permitted,
      {this.exact});
}

typedef ReminderStatus = ({
  bool enabled,
  bool? permitted,
  int? scheduled,
  bool? updated,
  bool limited,
  bool? exact,
});

typedef UpcomingDoses = Future<List<Map<String, dynamic>>> Function(
    String patient);

int? _accessStatus(Object? error) => switch (error) {
      DioException() => error.response?.statusCode,
      ApiException() => error.statusCode,
      _ => null,
    };

class ReminderService {
  final ReminderPort port;
  final ReminderStore store;
  final UpcomingDoses load;
  final Future<List<DateTime>> Function(String patient)? loadCareTimes;
  final DateTime Function() now;
  Future<void> _tail = Future.value();
  final _changes = StreamController<void>.broadcast();
  Stream<void> get changes => _changes.stream;
  void dispose() => unawaited(_changes.close());
  String? _owner;
  bool _bound = false;
  int _epoch = 0;
  ReminderService(
      {required this.port,
      required this.store,
      required this.load,
      this.loadCareTimes,
      DateTime Function()? now})
      : now = now ?? DateTime.now;
  Future<T> _serial<T>(Future<T> Function() work) {
    final result = _tail.then((_) => work());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<void> _save(Map<String, dynamic> state) async {
    await store.write(jsonEncode(state));
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<Map<String, dynamic>> _read({bool repair = false}) async {
    final text = await store.read();
    if (text == null) {
      return {'owner': _owner, 'next': 1000, 'circles': <String, dynamic>{}};
    }
    try {
      final state = jsonDecode(text) as Map<String, dynamic>;
      if (state['next'] is! int ||
          state['circles'] is! Map ||
          (state['next'] as int) < 1000) {
        throw const FormatException('Invalid reminder state');
      }
      for (final row in (state['circles'] as Map).values) {
        if (row is! Map ||
            row['ids'] is! List ||
            !(row['ids'] as List).every((id) => id is int && id >= 1000)) {
          throw const FormatException('Invalid reminder identifiers');
        }
      }
      // Older builds used active:false while reserving IDs for a program.
      // Preserve these IDs and the preference when recovering that state.
      for (final row in (state['circles'] as Map).values.cast<Map>()) {
        if (row['active'] == false) row['active'] = true;
      }
      return state;
    } catch (_) {
      if (!repair) rethrow;
      // Corrupt local metadata must never leave untracked notices active.
      _datesByCircle.clear();
      await port.cancelAll();
      final fresh = {
        'owner': _owner,
        'next': 1000,
        'circles': <String, dynamic>{}
      };
      await _save(fresh);
      return fresh;
    }
  }

  Future<void> bind(String? owner) {
    if (_bound && _owner == owner) return Future.value();
    _bound = true;
    _owner = owner;
    _datesByCircle.clear();
    final epoch = ++_epoch;
    return _serial(() async {
      if (epoch != _epoch) return;
      final state = await _read(repair: true);
      if (epoch != _epoch) return;
      if (owner == null || state['owner'] != owner) {
        await port.cancelAll();
        await _save({'owner': owner, 'next': 1000, 'circles': {}});
      } else {
        await _removeOrphans(state, epoch);
      }
    }).onError((Object error, StackTrace stack) {
      if (epoch == _epoch) _bound = false;
      Error.throwWithStackTrace(error, stack);
    });
  }

  Future<void> _removeOrphans(Map<String, dynamic> state, int epoch) async {
    final expected = <int>{
      for (final row in (state['circles'] as Map).values)
        ...(row['ids'] as List).cast<int>(),
    };
    for (final id in (await port.pendingIds()).difference(expected)) {
      if (epoch != _epoch) return;
      await port.cancel(id);
    }
  }

  final _datesByCircle = <String, List<DateTime>>{};

  Future<(T?, Object?)> _source<T>(Future<T> Function() load) async {
    try {
      return (await load(), null);
    } catch (error) {
      return (null, error);
    }
  }

  Future<List<DateTime>> _dates(String patient) async {
    final instant = now().toUtc();
    final careLoader = loadCareTimes;
    final (doses, care) = await (
      _source(() => load(patient)),
      _source(() => careLoader?.call(patient) ?? Future.value(<DateTime>[])),
    ).wait;
    final errors = [doses.$2, care.$2].nonNulls;
    for (final error in errors) {
      if (![403, 404].contains(_accessStatus(error))) throw error;
    }
    if (doses.$2 != null && (careLoader == null || care.$2 != null)) {
      throw doses.$2!;
    }
    final limit = instant.add(const Duration(hours: 24));
    final week = instant.add(const Duration(days: 7));
    final result = <DateTime>[];
    for (final row in doses.$1 ?? const <Map<String, dynamic>>[]) {
      if (row['status'] is! String || row['can_log'] is! bool) {
        throw const FormatException('Invalid reminder dose');
      }
      if (row['status'] == 'pending' && row['can_log'] == true) {
        final time = DateTime.parse(row['scheduled_at'] as String).toUtc();
        if (time.isAfter(instant) && !time.isAfter(limit)) result.add(time);
      }
    }
    return result
      ..addAll((care.$1 ?? const <DateTime>[])
          .where((time) => time.isAfter(instant) && !time.isAfter(week)));
  }

  Future<void> _refreshDates(
      Map<String, dynamic> state, String patient, int epoch) async {
    try {
      final dates = await _dates(patient);
      if (epoch == _epoch) _datesByCircle[patient] = dates;
    } catch (error) {
      if (epoch == _epoch) {
        _datesByCircle.remove(patient);
        if ([403, 404].contains(_accessStatus(error))) {
          await _disable(state, patient);
        } else {
          (state['circles'] as Map)[patient]['updated'] = false;
          await _save(state);
        }
      }
      rethrow;
    }
  }

  Future<Map<String, List<int>>> _reschedule(
      Map<String, dynamic> state, int epoch) async {
    final circles = (state['circles'] as Map).cast<String, dynamic>();
    final order = <(DateTime, String, int)>[];
    final instant = now().toUtc();
    final updating = circles.keys.where(_datesByCircle.containsKey).toList();
    if (updating.isEmpty || epoch != _epoch) return {};
    final reserved = <int>{
      for (final entry in circles.entries)
        if (!_datesByCircle.containsKey(entry.key))
          ...(entry.value['ids'] as List).cast<int>(),
    };
    for (final patient in updating) {
      for (final time in _datesByCircle[patient]!) {
        if (time.isAfter(instant)) order.add((time, patient, order.length));
      }
    }
    order.sort((a, b) {
      final date = a.$1.compareTo(b.$1);
      return date == 0 ? a.$3.compareTo(b.$3) : date;
    });
    for (final patient in updating) {
      for (final id in circles[patient]['ids'] as List) {
        await port.cancel(id as int);
      }
    }
    if (epoch != _epoch) return {};
    var counter = state['next'] as int;
    final assigned = {for (final patient in updating) patient: <int>[]};
    final scheduled = <(int, DateTime)>[];
    final capacity = reserved.length >= 60 ? 0 : 60 - reserved.length;
    for (final (time, patient, _) in order.take(capacity)) {
      int id;
      do {
        if (counter >= 2147483000) counter = 1000;
        id = counter++;
      } while (!reserved.add(id));
      assigned[patient]!.add(id);
      scheduled.add((id, time));
    }
    state['next'] = counter;
    // Record reservations before touching the platform, keeping opt-in intact.
    final due = <String, int>{};
    for (final (_, patient, _) in order) {
      due.update(patient, (count) => count + 1, ifAbsent: () => 1);
    }
    for (final entry in assigned.entries) {
      circles[entry.key]['ids'] = entry.value;
      circles[entry.key]['updated'] = false;
      circles[entry.key]['limited'] =
          entry.value.length < (due[entry.key] ?? 0);
    }
    await _save(state);
    try {
      for (final (id, time) in scheduled) {
        if (epoch != _epoch) return {};
        await port.schedule(id, time);
      }
      if (epoch != _epoch) return {};
      for (final patient in updating) {
        circles[patient]['updated'] = true;
      }
      await _save(state);
      return assigned;
    } catch (_) {
      for (final (id, _) in scheduled) {
        await port.cancel(id);
      }
      for (final patient in updating) {
        circles[patient]['ids'] = <int>[];
      }
      await _save(state);
      rethrow;
    }
  }

  Future<ReminderResult> enable(String patient,
          {bool askPermission = true}) async =>
      (await _updateCircle(patient,
          askPermission: askPermission, enable: true))!;

  Future<ReminderResult?> _updateCircle(String patient,
      {required bool askPermission, required bool enable}) {
    final epoch = _epoch;
    return _serial(() async {
      if (_owner == null) {
        if (!enable) return null;
        throw StateError('Inicia sesión para activar avisos.');
      }
      final state = await _read();
      if (state['owner'] != _owner || epoch != _epoch) {
        return const ReminderResult(0, 0, false);
      }
      final circles = (state['circles'] as Map).cast<String, dynamic>();
      if (!enable && !circles.containsKey(patient)) return null;
      if (!circles.containsKey(patient)) {
        circles[patient] = {'ids': <int>[], 'active': true, 'updated': false};
        await _save(state);
      }
      final permitted =
          askPermission ? await port.permission() : await port.allowed();
      if (epoch != _epoch) return const ReminderResult(0, 0, false);
      if (!permitted) {
        await _clearSchedules(state);
        return const ReminderResult(0, 0, false);
      }
      await _refreshDates(state, patient, epoch);
      if (epoch != _epoch) return const ReminderResult(0, 0, false);
      final dates = _datesByCircle[patient]!;
      for (final other in circles.keys.toList()) {
        if (other == patient ||
            (!enable && _datesByCircle.containsKey(other))) {
          continue;
        }
        try {
          await _refreshDates(state, other, epoch);
        } catch (_) {}
        if (epoch != _epoch) return const ReminderResult(0, 0, false);
      }
      final assigned = await _reschedule(state, epoch);
      if (epoch != _epoch) return const ReminderResult(0, 0, false);
      bool? exact;
      try {
        exact = await exactAllowed();
      } catch (_) {
        // The optional permission status does not change the scheduling result.
      }
      return ReminderResult(assigned[patient]?.length ?? 0, dates.length, true,
          exact: exact);
    });
  }

  Future<bool?> exactAllowed({bool ask = false}) async {
    final scheduler = port;
    if (scheduler is! ExactReminderPort) return null;
    final exact = scheduler as ExactReminderPort;
    return ask ? exact.requestExact() : exact.exactAllowed();
  }

  Future<Map?> _readCircle(String patient) async {
    final state = await _read();
    if (_owner == null || state['owner'] != _owner) return null;
    return (state['circles'] as Map)[patient] as Map?;
  }

  Future<bool> enabled(String patient) async =>
      (await _readCircle(patient))?['active'] == true;

  Future<ReminderStatus> status(String patient) async {
    final row = await _readCircle(patient);
    final enabled = row?['active'] == true;
    final (permission, pending, exact) = await (
      _source(port.allowed),
      _source(port.pendingIds),
      _source(() => enabled ? exactAllowed() : Future<bool?>.value()),
    ).wait;
    final ids = row?['ids'] as List? ?? const [];
    return (
      enabled: enabled,
      permitted: permission.$1,
      scheduled:
          pending.$1 == null ? null : ids.where(pending.$1!.contains).length,
      updated: row?['updated'] as bool?,
      limited: row?['limited'] == true,
      exact: exact.$1,
    );
  }

  Future<void> openNotificationSettings() async {
    final scheduler = port;
    if (scheduler is ReminderPermissionSettings) {
      await (scheduler as ReminderPermissionSettings)
          .openNotificationSettings();
    } else {
      await port.permission();
    }
  }

  Future<void> _disable(Map<String, dynamic> state, String patient) async {
    _datesByCircle.remove(patient);
    final row = (state['circles'] as Map).remove(patient) as Map?;
    for (final id in (row?['ids'] as List? ?? [])) {
      await port.cancel(id as int);
    }
    await _save(state);
  }

  Future<void> _clearSchedules(Map<String, dynamic> state) async {
    await port.cancelAll();
    _datesByCircle.clear();
    for (final row in (state['circles'] as Map).values) {
      row['ids'] = <int>[];
      row['updated'] = false;
    }
    await _save(state);
  }

  Future<void> disable(String patient) {
    final epoch = _epoch;
    return _serial(() async {
      if (epoch != _epoch) return;
      final state = await _read();
      await _disable(state, patient);
      await _reschedule(state, epoch);
    });
  }

  Future<ReminderResult?> reconcile(String patient) =>
      _updateCircle(patient, askPermission: false, enable: false);

  Future<void> reconcileAll() {
    final epoch = _epoch;
    return _serial(() async {
      if (_owner == null || epoch != _epoch) return;
      final state = await _read();
      if (state['owner'] != _owner || epoch != _epoch) return;
      await _removeOrphans(state, epoch);
      if (epoch != _epoch) return;
      final active = (state['circles'] as Map).keys.cast<String>().toList();
      if (active.isEmpty) return;
      final permitted = await port.allowed();
      if (epoch != _epoch) return;
      if (!permitted) {
        await _clearSchedules(state);
        return;
      }
      for (final patient in active) {
        try {
          await _refreshDates(state, patient, epoch);
        } catch (_) {}
        if (epoch != _epoch) return;
      }
      await _reschedule(state, epoch);
    });
  }
}

Future<List<Map<String, dynamic>>> upcomingDoses(
    ApiClient api, String patient) async {
  final result = <Map<String, dynamic>>[];
  String? today;
  for (int day = 0; day < 2; day++) {
    for (int page = 1; page <= 10; page++) {
      final response = await api.dio.get<Map<String, dynamic>>(
          '/patients/$patient/doses',
          queryParameters: {
            'page': page,
            if (day == 1) 'on': shiftCivilDate(today!, 1)
          });
      final json = response.data!;
      today ??= json['date'] as String;
      final canRecord = json['can_record_doses'] as bool;
      if (!canRecord) return [];
      result.addAll((json['items'] as List).cast<Map<String, dynamic>>());
      if (!(json['has_more'] as bool)) break;
      if (page == 10) {
        throw StateError('Este piloto limita la cantidad de avisos locales.');
      }
    }
  }
  return result;
}

Future<List<DateTime>> upcomingCareTimes(ApiClient api, String patient) async {
  final response =
      await api.dio.get<Map<String, dynamic>>('/patients/$patient/reminders');
  return (response.data!['times'] as List)
      .map((time) => DateTime.parse(time as String).toUtc())
      .toList();
}

final reminderServiceProvider = Provider<ReminderService>((ref) {
  final service = ReminderService(
      port: NativeReminderPort(ref.read(localNoticesProvider)),
      store: SecureReminderStore(),
      load: (patient) => upcomingDoses(ref.read(apiClientProvider), patient),
      loadCareTimes: (patient) =>
          upcomingCareTimes(ref.read(apiClientProvider), patient));
  ref.onDispose(service.dispose);
  return service;
});
