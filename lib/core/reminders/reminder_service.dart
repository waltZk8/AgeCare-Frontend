import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as zone_data;
import 'package:timezone/timezone.dart' as tz;
import '../network/api_client.dart';
import '../providers/core_providers.dart';
import '../utils/civil_date.dart';

abstract interface class ReminderPort {
  Future<bool> permission();
  Future<bool> allowed();
  Future<void> schedule(int id, DateTime utc);
  Future<void> cancel(int id);
  Future<void> cancelAll();
  Future<void> probe();
  Future<int> activeCount();
}

abstract interface class ReminderStore {
  Future<String?> read();
  Future<void> write(String value);
}

class SecureReminderStore implements ReminderStore {
  final _storage = const FlutterSecureStorage();
  @override
  Future<String?> read() => _storage.read(key: 'agecare_review_reminders_v1');
  @override
  Future<void> write(String value) =>
      _storage.write(key: 'agecare_review_reminders_v1', value: value);
}

class NativeReminderPort implements ReminderPort {
  final plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _initializing;
  bool get supported =>
      !kIsWeb &&
      [TargetPlatform.android, TargetPlatform.iOS]
          .contains(defaultTargetPlatform);
  Future<void> init() => _initializing ??= () async {
        if (!supported) return;
        zone_data.initializeTimeZones();
        await plugin.initialize(
            settings: const InitializationSettings(
                android: AndroidInitializationSettings('agecare_notification'),
                iOS: DarwinInitializationSettings(
                    requestAlertPermission: false,
                    requestSoundPermission: false,
                    requestBadgePermission: false)));
      }();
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
    await plugin.zonedSchedule(
        id: id,
        title: 'AgeCare: revisa la agenda',
        body:
            'Hay una toma programada. Abre la app y revisa las indicaciones vigentes antes de actuar.',
        scheduledDate: tz.TZDateTime.from(utc, tz.UTC),
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle);
  }

  @override
  Future<void> cancel(int id) async {
    await init();
    if (supported) await plugin.cancel(id: id);
  }

  @override
  Future<void> cancelAll() async {
    await init();
    if (supported) await plugin.cancelAll();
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
  const ReminderResult(this.scheduled, this.available, this.permitted);
}

typedef UpcomingDoses = Future<List<Map<String, dynamic>>> Function(
    String patient);

class ReminderService {
  final ReminderPort port;
  final ReminderStore store;
  final UpcomingDoses load;
  final DateTime Function() now;
  Future<void> _tail = Future.value();
  String? _owner;
  bool _bound = false;
  int _epoch = 0;
  ReminderService(
      {required this.port,
      required this.store,
      required this.load,
      DateTime Function()? now})
      : now = now ?? DateTime.now;
  Future<T> _serial<T>(Future<T> Function() work) {
    final result = _tail.then((_) => work());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<Map<String, dynamic>> _read() async {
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
      return state;
    } catch (_) {
      // Corrupt local metadata must never leave untracked notices active.
      await port.cancelAll();
      final fresh = {
        'owner': _owner,
        'next': 1000,
        'circles': <String, dynamic>{}
      };
      await store.write(jsonEncode(fresh));
      return fresh;
    }
  }

  Future<void> bind(String? owner) {
    if (_bound && _owner == owner) return Future.value();
    _bound = true;
    _owner = owner;
    _epoch++;
    return _serial(() async {
      final state = await _read();
      if (owner == null || state['owner'] != owner) {
        await port.cancelAll();
        await store
            .write(jsonEncode({'owner': owner, 'next': 1000, 'circles': {}}));
      }
    });
  }

  Future<ReminderResult> enable(String patient, {bool askPermission = true}) {
    final epoch = _epoch;
    return _serial(() async {
      if (_owner == null) {
        throw StateError('Inicia sesión para activar avisos.');
      }
      final state = await _read();
      if (state['owner'] != _owner) throw StateError('La sesión cambió.');
      final permitted =
          askPermission ? await port.permission() : await port.allowed();
      if (!permitted) {
        final circles = state['circles'] as Map;
        final row = circles.remove(patient) as Map?;
        for (final id in (row?['ids'] as List? ?? [])) {
          await port.cancel(id as int);
        }
        await store.write(jsonEncode(state));
        return const ReminderResult(0, 0, false);
      }
      final rows = await load(patient);
      if (epoch != _epoch) return const ReminderResult(0, 0, false);
      final instant = now().toUtc(),
          limit = now().toUtc().add(const Duration(hours: 24));
      final dates = rows
          .where((r) => r['status'] == 'pending' && r['can_log'] == true)
          .map((r) => DateTime.parse(r['scheduled_at'] as String).toUtc())
          .where((d) => d.isAfter(instant) && !d.isAfter(limit))
          .toList()
        ..sort();
      final circles = Map<String, dynamic>.from(state['circles'] as Map);
      final previous = circles[patient] as Map?;
      for (final id in (previous?['ids'] as List? ?? [])) {
        await port.cancel(id as int);
      }
      var counter = state['next'] as int;
      final occupied = circles.entries.where((e) => e.key != patient).fold<int>(
          0,
          (sum, e) => sum + (((e.value as Map)['ids'] as List?)?.length ?? 0));
      final chosen = dates.take((60 - occupied).clamp(0, 60)).toList();
      if (counter + chosen.length >= 2147483000) {
        await port.cancelAll();
        circles.clear();
        counter = 1000;
      }
      final ids = [for (int i = 0; i < chosen.length; i++) counter + i];
      circles[patient] = {'ids': ids, 'active': false};
      state['circles'] = circles;
      state['next'] = counter + ids.length;
      await store.write(jsonEncode(state));
      try {
        for (int i = 0; i < chosen.length; i++) {
          if (epoch != _epoch) {
            for (final id in ids) {
              await port.cancel(id);
            }
            return const ReminderResult(0, 0, false);
          }
          await port.schedule(ids[i], chosen[i]);
        }
        if (epoch != _epoch) {
          for (final id in ids) {
            await port.cancel(id);
          }
          return const ReminderResult(0, 0, false);
        }
        circles[patient] = {'ids': ids, 'active': true};
        await store.write(jsonEncode(state));
      } catch (_) {
        for (final id in ids) {
          await port.cancel(id);
        }
        circles.remove(patient);
        await store.write(jsonEncode(state));
        rethrow;
      }
      return ReminderResult(chosen.length, dates.length, true);
    });
  }

  Future<bool> enabled(String patient) => _serial(() async {
        final state = await _read();
        return state['owner'] == _owner &&
            ((state['circles'] as Map)[patient] as Map?)?['active'] == true;
      });
  Future<void> disable(String patient) => _serial(() async {
        final state = await _read();
        final circles = state['circles'] as Map;
        final row = circles.remove(patient) as Map?;
        for (final id in (row?['ids'] as List? ?? [])) {
          await port.cancel(id as int);
        }
        await store.write(jsonEncode(state));
      });
  Future<ReminderResult?> reconcile(String patient) async {
    if (await enabled(patient)) {
      try {
        return await enable(patient, askPermission: false);
      } catch (_) {
        await disable(patient);
        rethrow;
      }
    }
    return null;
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
      if (json['can_record_doses'] != true) {
        throw StateError(
            'Este perfil no puede activar recordatorios de administración.');
      }
      result.addAll((json['items'] as List).cast<Map<String, dynamic>>());
      if (json['has_more'] != true) break;
      if (page == 10) {
        throw StateError('Este piloto limita la cantidad de avisos locales.');
      }
    }
  }
  return result;
}

final reminderServiceProvider = Provider<ReminderService>((ref) =>
    ReminderService(
        port: NativeReminderPort(),
        store: SecureReminderStore(),
        load: (patient) =>
            upcomingDoses(ref.read(apiClientProvider), patient)));
