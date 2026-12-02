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
import 'care_alarm.dart';
import 'reminder_sync_client.dart';
import 'reminder_work.dart';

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
    implements
        ReminderPort,
        ExactReminderPort,
        ReminderPermissionSettings,
        CareAlarmPort {
  NativeReminderPort(this.local);
  final LocalNotices local;
  FlutterLocalNotificationsPlugin get plugin => local.plugin;
  bool get supported => local.supported;
  final _alarms = AndroidCareAlarms();
  bool _legacyRetired = false;
  Future<void> init() async {
    await local.init();
    if (local.android &&
        !_legacyRetired &&
        !(await plugin.pendingNotificationRequests())
            .any((row) => row.id >= 1000)) {
      // Initialize the replacements before removing the user's old channel.
      await _alarms.allowed();
      await local.androidPlugin
          ?.deleteNotificationChannel(channelId: 'agecare_review');
      _legacyRetired = true;
    }
  }

  @override
  bool get supportsAlarm => local.android;
  @override
  Future<bool> unreviewedChannelEnabled() => _alarms.unreviewedChannelEnabled();
  @override
  Future<Map<int, String>> alarmPhases() async =>
      supportsAlarm ? _alarms.phases() : {};
  @override
  Future<void> rearmAlarms() async {
    if (supportsAlarm) await _alarms.rearm();
  }

  @override
  Future<void> scheduleAlarm(int id, DateTime utc, {bool test = false}) =>
      _alarms.schedule(id, utc, test: test);
  static const details = NotificationDetails(
      android: AndroidNotificationDetails(
          'agecare_review_v2', 'Revisión de agenda',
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
      final answer = await plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      return answer == true && await allowed();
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
      if (!await _alarms.allowed()) return false;
      final channels = await local.androidPlugin?.getNotificationChannels();
      if (channels == null) {
        throw StateError('No pudimos comprobar los canales.');
      }
      return !channels.any((channel) =>
          channel.id == 'agecare_review_v2' &&
          channel.importance == Importance.none);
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
    final granted =
        await local.androidPlugin?.requestExactAlarmsPermission() ?? false;
    await rearmAlarms();
    return granted;
  }

  @override
  Future<void> cancel(int id) async {
    await init();
    if (supportsAlarm) await _alarms.cancel(id);
    if (supported) await plugin.cancel(id: id);
  }

  @override
  Future<void> cancelAll() async {
    await init();
    if (!supported) return;
    if (supportsAlarm) await _alarms.clear();
    for (final request in await plugin.pendingNotificationRequests()) {
      if (request.id >= 1000) await plugin.cancel(id: request.id);
    }
    for (final notice in await plugin.getActiveNotifications()) {
      final id = notice.id;
      if (id != null &&
          (local.android
              ? ['agecare_review', 'agecare_review_v2']
                  .contains(notice.channelId)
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
      if (supportsAlarm) ...await _alarms.pending(),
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
  bool? medications,
  DateTime? lastUpdated,
});

typedef ReminderWork = Future<void> Function(bool enabled);
typedef ReminderLock = Future<T> Function<T>(Future<T> Function() work);
typedef CalendarReader = Future<ReminderSyncCalendar> Function(
    String token, Map<String, List<String>> tracked);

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
  final LoadCareAlarms? loadEntries;
  final DateTime Function() now;
  final ReminderSyncStore? syncStore;
  final ReminderLock? lock;
  final Future<ReminderSyncLease?> Function(String owner)? issueSync;
  final ReminderWork? reminderWork;
  String? _lastState;
  Future<void>? _preparingSync;
  DateTime? _lastIssueAttempt;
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
      this.loadEntries,
      this.syncStore,
      this.lock,
      this.issueSync,
      this.reminderWork,
      DateTime Function()? now})
      : now = now ?? DateTime.now;
  Future<T> _serial<T>(Future<T> Function() work) {
    final result = _tail.then((_) =>
        lock?.call(() async {
          if (await store.read() != _lastState) _datesByCircle.clear();
          return work();
        }) ??
        work());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<void> _save(Map<String, dynamic> state) async {
    final encoded = jsonEncode(state);
    await store.write(encoded);
    _lastState = encoded;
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
    _lastIssueAttempt = null;
    _datesByCircle.clear();
    final epoch = ++_epoch;
    return _serial(() async {
      if (epoch != _epoch) return;
      final state = await _read(repair: true);
      if (epoch != _epoch) return;
      if (owner == null || state['owner'] != owner) {
        await port.cancelAll();
        await _save({'owner': owner, 'next': 1000, 'circles': {}});
        await _stopBackground();
      } else {
        await _removeOrphans(state, epoch);
      }
    }).onError((Object error, StackTrace stack) {
      if (epoch == _epoch) _bound = false;
      Error.throwWithStackTrace(error, stack);
    });
  }

  Future<void> _stopBackground() async {
    try {
      await syncStore?.write(null);
    } finally {
      await reminderWork?.call(false);
    }
  }

  void _prepareBackground() {
    if (syncStore == null || issueSync == null || _preparingSync != null) {
      return;
    }
    final epoch = _epoch;
    final job = _ensureBackground().catchError((Object _) {});
    _preparingSync = job;
    unawaited(job.whenComplete(() {
      _preparingSync = null;
      if (epoch != _epoch) _prepareBackground();
    }));
  }

  Future<void> _ensureBackground() async {
    final owner = _owner;
    final epoch = _epoch;
    if (owner == null) return;
    final action = await _serial(() async {
      final state = await _read();
      if (epoch != _epoch ||
          state['owner'] != owner ||
          (state['circles'] as Map).isEmpty ||
          !await port.allowed()) {
        return false;
      }
      final lease = await syncStore!.read();
      if (lease?.owner == owner &&
          lease!.expires.isAfter(now().add(const Duration(hours: 12)))) {
        await reminderWork?.call(true);
        return false;
      }
      final instant = now();
      if (_lastIssueAttempt != null &&
          instant.difference(_lastIssueAttempt!) < const Duration(minutes: 1)) {
        return false;
      }
      _lastIssueAttempt = instant;
      return true;
    });
    if (!action) return;
    final lease = await issueSync!(owner);
    if (lease == null || lease.owner != owner) return;
    await _serial(() async {
      final state = await _read();
      if (epoch != _epoch ||
          state['owner'] != owner ||
          (state['circles'] as Map).isEmpty ||
          !await port.allowed()) {
        return;
      }
      await syncStore!.write(lease);
      await reminderWork?.call(true);
    });
  }

  static List<String> _tracked(Map circle) => ((circle['alarms'] as Map?) ?? {})
      .values
      .map((item) => CareAlarmEntry.fromJson(item as Map))
      .where((entry) => entry.audible)
      .map((entry) => entry.reference)
      .toSet()
      .take(60)
      .toList();

  Future<bool> syncInBackground(CalendarReader loadCalendar) async {
    final storage = syncStore;
    if (storage == null) return true;
    final snapshot = await _serial(() async {
      final state = await _read();
      final lease = await storage.read();
      final circles = (state['circles'] as Map).cast<String, Map>();
      if (lease == null ||
          state['owner'] != lease.owner ||
          circles.isEmpty ||
          !lease.expires.isAfter(now()) ||
          !await port.allowed()) {
        return null;
      }
      return (
        state: jsonEncode(state),
        lease: lease,
        tracked: circles.map((id, circle) => MapEntry(id, _tracked(circle)))
      );
    });
    if (snapshot == null) return true;

    ReminderSyncCalendar? calendar;
    ReminderSyncRejected? rejected;
    try {
      calendar = await loadCalendar(snapshot.lease.token, snapshot.tracked);
    } on ReminderSyncRejected catch (error) {
      rejected = error;
    } catch (_) {
      return false;
    }

    final denial = rejected;
    return _serial(() async {
      final state = await _read();
      if (await storage.read() != snapshot.lease) return true;
      if (jsonEncode(state) != snapshot.state) return false;
      if (denial != null) {
        await storage.write(null);
        if (!denial.expired) {
          state.remove('alarmTargets');
          await _clearSchedules(state);
        }
        return true;
      }
      if (!await port.allowed()) return true;
      final result = calendar!;
      final circles = state['circles'] as Map;
      for (final id in result.unavailable) {
        await _disable(state, id);
      }
      if (circles.isEmpty) {
        await storage.write(null);
        return true;
      }
      await alarms?.rearmAlarms();
      _datesByCircle
        ..clear()
        ..addAll(result.feeds);
      for (final entry in result.feeds.entries) {
        circles[entry.key]['medications'] = entry.value.medications;
      }
      await _reschedule(state, _epoch);
      return true;
    });
  }

  Future<void> _removeOrphans(Map<String, dynamic> state, int epoch) async {
    final expected = <int>{
      if (state['alarmTest'] == true) AndroidCareAlarms.testId,
      for (final row in (state['circles'] as Map).values)
        ...(row['ids'] as List).cast<int>(),
    };
    for (final id in (await port.pendingIds()).difference(expected)) {
      if (epoch != _epoch) return;
      await port.cancel(id);
    }
  }

  final _datesByCircle = <String, CareAlarmFeed>{};

  CareAlarmPort? get alarms {
    final scheduler = port;
    if (scheduler is CareAlarmPort &&
        (scheduler as CareAlarmPort).supportsAlarm) {
      return scheduler as CareAlarmPort;
    }
    return null;
  }

  Future<void> testAlarm() => _serial(() async {
        final scheduler = alarms;
        final owner = _owner;
        final epoch = _epoch;
        if (scheduler == null || owner == null || !await port.allowed()) {
          throw StateError('Los avisos de alarma no están disponibles.');
        }
        final state = await _read();
        if (epoch != _epoch || state['owner'] != owner) {
          throw StateError('La sesión cambió.');
        }
        state['alarmTest'] = true;
        await _save(state);
        await port.cancel(AndroidCareAlarms.testId);
        if (epoch != _epoch) return;
        await scheduler.scheduleAlarm(
            AndroidCareAlarms.testId, now().add(const Duration(seconds: 8)),
            test: true);
      });

  Future<CareAlarmTarget?> target(int id, String owner) async {
    final state = await _read();
    if (state['owner'] != owner) return null;
    final target = (state['alarmTargets'] as Map?)?[id.toString()] as Map?;
    if (target == null) return null;
    return (
      patient: target['patient'] as String,
      entry: CareAlarmEntry.fromJson(target)
    );
  }

  Future<(T?, Object?)> _source<T>(Future<T> Function() load) async {
    try {
      return (await load(), null);
    } catch (error) {
      return (null, error);
    }
  }

  Future<bool?> unreviewedChannelEnabled() async =>
      (await _source(() async => await alarms?.unreviewedChannelEnabled())).$1;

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
      final circle = (state['circles'] as Map)[patient] as Map;
      final tracked = _tracked(circle);
      CareAlarmFeed? typed;
      try {
        typed = await loadEntries?.call(patient, tracked);
      } catch (error) {
        if (![403, 404].contains(_accessStatus(error))) rethrow;
      }
      final result = typed ??
          (
            entries: (await _dates(patient))
                .indexed
                .map((row) => CareAlarmEntry(
                    CareAlarmKind.legacy, row.$1.toString(), row.$2))
                .toList(),
            medications: null,
          );
      if (epoch == _epoch) {
        _datesByCircle[patient] = result;
        if (result.medications == null) {
          circle.remove('medications');
        } else {
          circle['medications'] = result.medications;
        }
      }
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

  Map<int, CareAlarmEntry> _storedAlarms(Map circle) => {
        for (final row in ((circle['alarms'] as Map?) ?? {}).entries)
          int.parse(row.key as String):
              CareAlarmEntry.fromJson(row.value as Map),
      };

  Future<Map<String, List<int>>> _reschedule(
      Map<String, dynamic> state, int epoch) async {
    final circles = (state['circles'] as Map).cast<String, dynamic>();
    final order = <(CareAlarmEntry, String, int)>[];
    final instant = now().toUtc();
    final updating = circles.keys.where(_datesByCircle.containsKey).toList();
    if (updating.isEmpty || epoch != _epoch) return {};
    final reserved = <int>{
      for (final entry in circles.entries)
        if (!_datesByCircle.containsKey(entry.key))
          ...(entry.value['ids'] as List).cast<int>(),
    };
    final scheduler = alarms;
    final phases = await scheduler?.alarmPhases() ?? {};
    final assigned = {for (final patient in updating) patient: <int>[]};
    final byCircle = {
      for (final patient in updating) patient: <String, dynamic>{}
    };
    final reusable = <(String, String), int>{};
    final due = <String, int>{};
    for (final patient in updating) {
      final circle = circles[patient] as Map;
      final feed = _datesByCircle[patient]!;
      final entries = {for (final entry in feed.entries) entry.key: entry};
      final stored = _storedAlarms(circle);
      for (final id in (circle['ids'] as List).cast<int>()) {
        if (epoch != _epoch) return {};
        final prior = stored[id];
        final phase = phases[id];
        if (phase == 'missed' && prior != null) {
          // Keep the missed notice independently of the next programming.
          if (entries[prior.key]?.at == prior.at) entries.remove(prior.key);
          continue;
        }
        final valid = prior != null &&
            (entries[prior.key]?.at == prior.at || feed.medications == null);
        if (valid &&
            phase == 'scheduled' &&
            feed.medications != null &&
            prior.at.isAfter(instant)) {
          reusable[(patient, prior.key)] = id;
        } else if (valid && phase != null) {
          assigned[patient]!.add(id);
          reserved.add(id);
          byCircle[patient]![id.toString()] = prior.toJson();
          entries.remove(prior.key);
          if (feed.medications == null) {
            // During an API rollback, avoid a second generic alarm at the same time.
            final duplicate = entries.values
                .where((entry) => entry.at == prior.at)
                .firstOrNull;
            if (duplicate != null) entries.remove(duplicate.key);
          }
        } else {
          await port.cancel(id);
        }
      }
      for (final entry in entries.values) {
        if (entry.at.isAfter(instant)) {
          order.add((entry, patient, order.length));
        }
      }
      due[patient] = assigned[patient]!.length;
    }
    order.sort((a, b) {
      final time = a.$1.at.compareTo(b.$1.at);
      return time == 0 ? a.$3.compareTo(b.$3) : time;
    });
    if (epoch != _epoch) return {};
    var counter = state['next'] as int;
    final scheduled = <(int, CareAlarmEntry)>[];
    final capacity = reserved.length >= 60 ? 0 : 60 - reserved.length;
    final targets = (state['alarmTargets'] as Map?) ?? <String, dynamic>{};
    final allocated = {...reserved, ...reusable.values};
    for (final (entry, patient, _) in order.take(capacity)) {
      final existing = reusable.remove((patient, entry.key));
      int id = existing ?? 0;
      if (existing == null) {
        do {
          if (counter >= 2147483000) counter = 1000;
          id = counter++;
        } while (!allocated.add(id));
        scheduled.add((id, entry));
      }
      reserved.add(id);
      assigned[patient]!.add(id);
      if (scheduler != null && entry.audible) {
        byCircle[patient]![id.toString()] = entry.toJson();
        targets[id.toString()] = {...entry.toJson(), 'patient': patient};
      }
    }
    for (final id in reusable.values) {
      if (epoch != _epoch) return {};
      await port.cancel(id);
    }
    state['next'] = counter;
    for (final key in targets.keys.toList()) {
      if (targets.length <= 120) break;
      final id = int.parse(key as String);
      if (!reserved.contains(id) && phases[id] != 'missed') targets.remove(key);
    }
    state['alarmTargets'] = targets;
    // Record reservations before touching the platform, keeping opt-in intact.
    for (final (_, patient, _) in order) {
      due.update(patient, (count) => count + 1, ifAbsent: () => 1);
    }
    for (final entry in assigned.entries) {
      circles[entry.key]['ids'] = entry.value;
      circles[entry.key]['alarms'] = byCircle[entry.key];
      circles[entry.key]['updated'] = false;
      circles[entry.key]['limited'] =
          entry.value.length < (due[entry.key] ?? 0);
    }
    await _save(state);
    try {
      for (final (id, entry) in scheduled) {
        if (epoch != _epoch) return {};
        if (scheduler != null && entry.audible) {
          await scheduler.scheduleAlarm(id, entry.at);
        } else {
          await port.schedule(id, entry.at);
        }
      }
      await scheduler?.rearmAlarms();
      if (epoch != _epoch) return {};
      for (final patient in updating) {
        circles[patient]['updated'] = true;
        circles[patient]['lastUpdated'] = now().toUtc().toIso8601String();
      }
      await _save(state);
      return assigned;
    } catch (_) {
      for (final (id, _) in scheduled) {
        await port.cancel(id);
      }
      final failed = scheduled.map((entry) => entry.$1).toSet();
      for (final (id, _) in scheduled) {
        targets.remove(id.toString());
      }
      for (final patient in updating) {
        assigned[patient]!.removeWhere(failed.contains);
        byCircle[patient]!
            .removeWhere((id, _) => failed.contains(int.parse(id)));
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
        circles[patient] = <String, dynamic>{
          'ids': <int>[],
          'active': true,
          'updated': false
        };
        await _save(state);
      }
      final permitted =
          askPermission ? await port.permission() : await port.allowed();
      if (epoch != _epoch) return const ReminderResult(0, 0, false);
      if (!permitted) {
        await _clearSchedules(state);
        return const ReminderResult(0, 0, false);
      }
      await alarms?.rearmAlarms();
      await _refreshDates(state, patient, epoch);
      if (epoch != _epoch) return const ReminderResult(0, 0, false);
      final dates = _datesByCircle[patient]!.entries;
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
    }).whenComplete(_prepareBackground);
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
      medications: row?['medications'] as bool?,
      lastUpdated: DateTime.tryParse(row?['lastUpdated'] as String? ?? ''),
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
    final targets = (state['alarmTargets'] as Map?) ?? {};
    final ids = <int>{
      ...(row?['ids'] as List? ?? []).cast<int>(),
      for (final entry in targets.entries)
        if (entry.value['patient'] == patient) int.parse(entry.key as String),
    };
    for (final id in ids) {
      await port.cancel(id);
    }
    (state['alarmTargets'] as Map?)
        ?.removeWhere((_, target) => target['patient'] == patient);
    await _save(state);
  }

  Future<void> _clearSchedules(Map<String, dynamic> state) async {
    await port.cancelAll();
    _datesByCircle.clear();
    for (final row in (state['circles'] as Map).values) {
      row['ids'] = <int>[];
      row['alarms'] = <String, dynamic>{};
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
      if ((state['circles'] as Map).isEmpty) await _stopBackground();
      if (state.remove('alarmTest') == true) {
        await port.cancel(AndroidCareAlarms.testId);
        await _save(state);
      }
      await _reschedule(state, epoch);
    }).whenComplete(_prepareBackground);
  }

  Future<ReminderResult?> reconcile(String patient) =>
      _updateCircle(patient, askPermission: false, enable: false);

  Future<void> reconcileAll() {
    final epoch = _epoch;
    return _serial(() async {
      if (_owner == null || epoch != _epoch) return;
      final state = await _read();
      if (state['owner'] != _owner || epoch != _epoch) return;
      await alarms?.rearmAlarms();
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
    }).whenComplete(_prepareBackground);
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

Future<CareAlarmFeed?> upcomingCareAlarms(
    ApiClient api, String patient, List<String> tracked) async {
  final response = await api.dio.get<Map<String, dynamic>>(
    '/patients/$patient/reminders',
    queryParameters: {
      'dose_hours': 72,
      if (tracked.isNotEmpty) 'tracked': tracked
    },
  );
  final body = response.data!;
  if (!body.containsKey('entries')) {
    final times = (body['times'] as List)
        .map((time) => DateTime.parse(time as String).toUtc())
        .toList();
    try {
      final limit = DateTime.now().toUtc().add(const Duration(hours: 24));
      for (final row in await upcomingDoses(api, patient)) {
        if (row['status'] is! String || row['can_log'] is! bool) {
          throw const FormatException('Respuesta de tomas inválida.');
        }
        if (row['status'] == 'pending' && row['can_log'] == true) {
          final at = DateTime.parse(row['scheduled_at'] as String).toUtc();
          if (!at.isAfter(limit)) times.add(at);
        }
      }
    } catch (error) {
      if (![403, 404].contains(_accessStatus(error))) rethrow;
    }
    return (
      entries: [
        for (final (index, at) in times.indexed)
          CareAlarmEntry(CareAlarmKind.legacy, index.toString(), at),
      ],
      medications: null
    );
  }
  final medications = body['can_receive_medication_reminders'] as bool;
  final entries = (body['entries'] as List)
      .whereType<Map>()
      .where((entry) =>
          CareAlarmKind.values.any((kind) => kind.name == entry['kind']))
      .map(CareAlarmEntry.fromJson)
      .where((entry) => entry.kind != CareAlarmKind.dose || medications)
      .toList();
  return (entries: entries, medications: medications);
}

final reminderServiceProvider = Provider<ReminderService>((ref) {
  final port = NativeReminderPort(ref.read(localNoticesProvider));
  final service = ReminderService(
      port: port,
      store: SecureReminderStore(),
      lock: port.supportsAlarm ? AndroidCareAlarms().withReminderLock : null,
      syncStore: port.supportsAlarm ? SecureReminderSyncStore() : null,
      reminderWork: port.supportsAlarm ? setReminderWork : null,
      issueSync: port.supportsAlarm
          ? (owner) async {
              final cancel = CancelToken();
              final timeout = Timer(const Duration(seconds: 8), cancel.cancel);
              try {
                final response = await ref
                    .read(apiClientProvider)
                    .dio
                    .post<Map<String, dynamic>>('/reminder-sync/credential',
                        cancelToken: cancel);
                return reminderSyncLease(owner, response.data!);
              } on DioException catch (error) {
                if (error.response?.statusCode == 404) return null;
                rethrow;
              } finally {
                timeout.cancel();
              }
            }
          : null,
      load: (patient) => upcomingDoses(ref.read(apiClientProvider), patient),
      loadEntries: (patient, tracked) =>
          upcomingCareAlarms(ref.read(apiClientProvider), patient, tracked),
      loadCareTimes: (patient) =>
          upcomingCareTimes(ref.read(apiClientProvider), patient));
  ref.onDispose(service.dispose);
  return service;
});
