import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../storage/device_storage.dart';
import 'care_alarm.dart';

typedef ReminderSyncLease = ({String owner, String token, DateTime expires});
typedef ReminderSyncCalendar = ({
  Map<String, CareAlarmFeed> feeds,
  Set<String> unavailable
});

abstract interface class ReminderSyncStore {
  Future<ReminderSyncLease?> read();
  Future<void> write(ReminderSyncLease? value);
}

class SecureReminderSyncStore implements ReminderSyncStore {
  static const _key = 'reminder_sync_credential_v1';
  @override
  Future<ReminderSyncLease?> read() async {
    final raw = await deviceStorage.read(key: _key);
    if (raw == null) return null;
    final value = jsonDecode(raw) as Map;
    return reminderSyncLease(value['owner'] as String, value);
  }

  @override
  Future<void> write(ReminderSyncLease? value) => value == null
      ? deviceStorage.delete(key: _key)
      : deviceStorage.write(
          key: _key,
          value: jsonEncode({
            'owner': value.owner,
            'token': value.token,
            'expires_at': value.expires.toIso8601String(),
          }));
}

ReminderSyncLease reminderSyncLease(String owner, Map value) {
  final token = value['token'] as String;
  if (!RegExp(r'^ars1_[A-Za-z0-9_-]{43}$').hasMatch(token)) {
    throw const FormatException('Credencial de agenda inválida.');
  }
  return (
    owner: owner,
    token: token,
    expires: DateTime.parse(value['expires_at'] as String).toUtc()
  );
}

class ReminderSyncRejected implements Exception {
  const ReminderSyncRejected({required this.expired});
  final bool expired;
}

Future<ReminderSyncCalendar> readReminderCalendar(
    String origin, String token, Map<String, List<String>> tracked) async {
  final client = Dio(BaseOptions(
    baseUrl: '$origin/api/v1',
    followRedirects: false,
    connectTimeout: const Duration(seconds: 5),
    receiveTimeout: const Duration(seconds: 8),
    sendTimeout: const Duration(seconds: 5),
  ));
  final requests = tracked.entries.toList();
  final feeds = <String, CareAlarmFeed>{};
  final unavailable = <String>{};
  try {
    for (var start = 0; start < requests.length; start += 60) {
      if (start != 0) await Future<void>.delayed(const Duration(seconds: 5));
      final batch = requests.skip(start).take(60).toList();
      final cancel = CancelToken();
      final timeout = Timer(const Duration(seconds: 12), cancel.cancel);
      try {
        final response = await client.post<Map<String, dynamic>>(
          '/reminder-sync/calendar',
          options: Options(headers: {'Authorization': 'Bearer $token'}),
          cancelToken: cancel,
          data: {
            'circles': [
              for (final entry in batch)
                {'id': entry.key, 'tracked': entry.value}
            ]
          },
        );
        final calendar = decodeReminderCalendar(
            response.data, batch.map((entry) => entry.key).toSet());
        feeds.addAll(calendar.feeds);
        unavailable.addAll(calendar.unavailable);
      } finally {
        timeout.cancel();
      }
    }
    return (feeds: feeds, unavailable: unavailable);
  } on DioException catch (error) {
    final body = error.response?.data;
    final envelope = body is Map ? body['error'] : null;
    final code = envelope is Map ? envelope['code'] : null;
    if (error.response?.statusCode == 401 &&
        (code == 'REMINDER_SYNC_REJECTED' || code == 'REMINDER_SYNC_EXPIRED')) {
      throw ReminderSyncRejected(expired: code == 'REMINDER_SYNC_EXPIRED');
    }
    rethrow;
  } finally {
    client.close(force: true);
  }
}

ReminderSyncCalendar decodeReminderCalendar(Map? body, Set<String> expected) {
  final circles = body?['circles'] as Map;
  final rejected = (body?['unavailable'] as List).cast<String>();
  final actual = {...circles.keys, ...rejected};
  if (actual.length != circles.length + rejected.length ||
      actual.length != expected.length ||
      !actual.containsAll(expected)) {
    throw const FormatException('La agenda no corresponde a la solicitud.');
  }
  final feeds = <String, CareAlarmFeed>{};
  for (final row in circles.entries) {
    final value = row.value as Map;
    final entries = (value['entries'] as List).cast<Map>();
    final medications = value['medications'] as bool;
    final valid = <CareAlarmEntry>[];
    for (final item in entries) {
      final kind = item['kind'] as String;
      if (!CareAlarmKind.values.any((type) => type.name == kind)) continue;
      final entry = CareAlarmEntry.fromJson(item);
      if (entry.kind == CareAlarmKind.dose && !medications) {
        throw const FormatException('La agenda contiene tomas sin permiso.');
      }
      valid.add(entry);
    }
    feeds[row.key as String] = (entries: valid, medications: medications);
  }
  return (feeds: feeds, unavailable: rejected.toSet());
}
