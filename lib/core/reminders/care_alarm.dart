import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum CareAlarmKind { activity, dose, control, legacy }

class CareAlarmEntry {
  const CareAlarmEntry(this.kind, this.reference, this.at);
  final CareAlarmKind kind;
  final String reference;
  final DateTime at;

  bool get audible =>
      kind == CareAlarmKind.activity || kind == CareAlarmKind.dose;
  String get key => '${kind.name}:$reference';

  Map<String, dynamic> toJson() =>
      {'kind': kind.name, 'id': reference, 'at': at.toIso8601String()};

  factory CareAlarmEntry.fromJson(Map json) {
    final kind = CareAlarmKind.values.byName(json['kind'] as String);
    final reference = json['id'] as String;
    if (reference.isEmpty) {
      throw const FormatException('Falta el identificador.');
    }
    return CareAlarmEntry(
        kind, reference, DateTime.parse(json['at'] as String).toUtc());
  }
}

typedef CareAlarmFeed = ({List<CareAlarmEntry> entries, bool? medications});
typedef CareAlarmTarget = ({String patient, CareAlarmEntry entry});
typedef LoadCareAlarms = Future<CareAlarmFeed?> Function(
    String patient, List<String> tracked);

/// Optional extension of the local scheduler. Android can repeat alarms when
/// Dart is stopped. Other platforms keep the existing local notification.
abstract interface class CareAlarmPort {
  bool get supportsAlarm;
  Future<bool> unreviewedChannelEnabled();
  Future<void> scheduleAlarm(int id, DateTime utc, {bool test = false});
  Future<Map<int, String>> alarmPhases();
  Future<void> rearmAlarms();
}

class AndroidCareAlarms {
  static const testId = 999;
  static const channel = MethodChannel('cl.agecare.app/care_alarms');
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static final _taps = StreamController<void>.broadcast();
  static Stream<void> get taps => _taps.stream;
  static final _helpTaps = StreamController<void>.broadcast();
  static Stream<void> get helpTaps => _helpTaps.stream;

  static void listen() {
    if (!supported) return;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'tap') _taps.add(null);
      if (call.method == 'helpTap') _helpTaps.add(null);
    });
  }

  static Future<List<int>?> takeTap() =>
      supported ? channel.invokeListMethod<int>('takeTap') : Future.value();

  Future<bool> allowed() async =>
      (await channel.invokeMethod<bool>('permitted'))!;

  Future<bool> unreviewedChannelEnabled() async =>
      (await channel.invokeMethod<bool>('unreviewedChannelEnabled'))!;

  Future<void> schedule(int id, DateTime utc, {bool test = false}) =>
      channel.invokeMethod('schedule',
          {'id': id, 'time': utc.millisecondsSinceEpoch, 'test': test});

  Future<void> cancel(int id) => channel.invokeMethod('cancel', {'id': id});
  Future<void> clear() => channel.invokeMethod('clear');
  Future<void> rearm() => channel.invokeMethod('rearm');
  Future<T> withReminderLock<T>(Future<T> Function() work,
      {bool hintQueue = false}) async {
    final clock = Stopwatch()..start();
    while (await channel.invokeMethod<bool>('tryLock', hintQueue) != true) {
      if (clock.elapsed >= const Duration(seconds: 10)) {
        throw TimeoutException('No pudimos acceder a los recordatorios.');
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    try {
      return await work();
    } finally {
      await channel.invokeMethod<void>('unlock', hintQueue);
    }
  }

  Future<List<int>> pending() async =>
      (await channel.invokeListMethod<int>('pending')) ?? [];

  Future<Map<int, String>> phases() async {
    final result = (await channel.invokeMapMethod<String, String>('phases'))!;
    return {for (final row in result.entries) int.parse(row.key): row.value};
  }
}
