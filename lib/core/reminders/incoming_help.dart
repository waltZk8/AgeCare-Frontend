import 'dart:async';
import 'dart:io' show Platform;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../providers/core_providers.dart';
import '../utils/request_id.dart';
import 'care_alarm.dart';

class AndroidIncomingHelp {
  static const channel = AndroidCareAlarms.channel;

  static Future<bool> permitted() async =>
      AndroidCareAlarms.supported &&
      (await channel.invokeMethod<bool>('helpPermitted') ?? false);

  static Future<bool> offer(String id, DateTime until,
          {bool test = false, String? patient}) async =>
      await channel.invokeMethod<bool>('offerHelp', {
        'id': id,
        'expires': until.millisecondsSinceEpoch,
        'test': test,
        if (patient != null) 'patient': patient,
      }) ??
      false;

  static Future<bool> tryLocal() async =>
      AndroidCareAlarms.supported &&
      await offer(
          newRequestId(), DateTime.now().add(const Duration(minutes: 1)),
          test: true);

  static Future<String?> takeTap() =>
      channel.invokeMethod<String>('takeHelpTap');

  static Future<String?> patient(String id) async =>
      !kIsWeb && Platform.isAndroid
          ? channel.invokeMethod<String>('helpPatient', id)
          : null;

  static Future<void> resolve(String id) async {
    if (!kIsWeb && Platform.isAndroid) {
      await channel.invokeMethod<void>('resolveHelp', id);
    }
  }

  static Future<void> clear() async {
    if (!kIsWeb && Platform.isAndroid) {
      await AndroidCareAlarms().withReminderLock(
          () => channel.invokeMethod<void>('clearIncomingHelp'));
    }
  }
}

Future<void> receiveHelpRing(
    Map<String, dynamic> data, Future<String?> Function() readOwner) async {
  if (!AndroidCareAlarms.supported) return;
  final ticket = data['ticket'];
  if (ticket is! String || ticket.length < 20 || ticket.length > 400) return;
  final client = Dio(BaseOptions(
    baseUrl: '${AppConfig.apiBaseUrl}/api/v1',
    followRedirects: false,
    connectTimeout: const Duration(seconds: 3),
    receiveTimeout: const Duration(seconds: 4),
    sendTimeout: const Duration(seconds: 3),
  ));
  final cancel = CancelToken();
  final cutoff = Timer(const Duration(seconds: 5), cancel.cancel);
  try {
    final owner = await readOwner();
    if (owner == null) return;
    final result = await client.post<Map<String, dynamic>>(
        '/help-alerts/ring/validate',
        data: {'ticket': ticket},
        cancelToken: cancel);
    final row = result.data;
    if (row?['owner'] != owner) return;
    final expires = DateTime.tryParse(row?['expires_at'] as String? ?? '');
    if (expires == null || !expires.isAfter(DateTime.now())) return;
    await AndroidCareAlarms().withReminderLock(() async {
      if (await readOwner() == owner) {
        await AndroidIncomingHelp.offer(row!['id'] as String, expires,
            test: row['simulation'] == true,
            patient: row['patient_id'] as String?);
      }
    });
  } catch (_) {
    // The server sends the regular notification independently of this signal.
  } finally {
    cutoff.cancel();
    client.close(force: true);
  }
}

@immutable
class HelpState {
  const HelpState(this.state, this.name, this.devices, this.byMe,
      {this.patient,
      this.responseUntil,
      this.canRespond = true,
      this.simulation = false});
  final String state;
  final String? name;
  final int devices;
  final bool byMe;
  final String? patient;
  final DateTime? responseUntil;
  final bool canRespond;
  final bool simulation;

  factory HelpState.fromJson(Map<String, dynamic> row) => HelpState(
      row['state'] as String,
      row['attended_by'] as String?,
      row['devices_accepted'] as int,
      row['by_me'] == true,
      patient: row['patient_id'] as String?,
      responseUntil: DateTime.tryParse(row['response_until'] as String? ?? ''),
      canRespond: row['can_respond'] == true,
      simulation: row['simulation'] == true);
}

Future<T> withHelpTimeout<T>(Future<T> Function(CancelToken) action) async {
  final cancel = CancelToken();
  final timer = Timer(const Duration(seconds: 6), cancel.cancel);
  try {
    return await action(cancel);
  } finally {
    timer.cancel();
  }
}

final helpEligibilityProvider = FutureProvider.autoDispose<bool>((ref) async {
  final api = ref.watch(apiClientProvider).dio;
  final response = await withHelpTimeout((cancel) =>
      api.get<Map<String, dynamic>>('/notifications/push/config',
          queryParameters: {'help_alerts': true}, cancelToken: cancel));
  return response.data?['help_eligible'] == true;
});
