import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/providers/core_providers.dart';
import '../../core/storage/device_storage.dart';
import '../auth/presentation/providers/session_provider.dart';

typedef TermsDecision = ({bool pending, Map<String, dynamic>? data});

String _key(String user) => 'terms:pending:${AppConfig.apiBaseUrl}:$user';

final termsReadPending = Provider<Future<bool?> Function(String)>(
  (_) => (user) async => switch (await deviceStorage.read(key: _key(user))) {
        '1' => true,
        '0' => false,
        _ => null,
      },
);
final termsWritePending = Provider<Future<void> Function(String, bool)>(
  (_) => (user, pending) => deviceStorage.write(
        key: _key(user),
        value: pending ? '1' : '0',
      ),
);

// Separate per-user memory keeps the confirmed decision if storage is unavailable.
final termsKnown = Provider<Map<String, bool>>((_) => {});

void rememberTerms(Map<String, bool> known,
    Future<void> Function(String, bool) save, String user, bool pending) {
  if (known[user] == pending) return;
  known[user] = pending;
  unawaited(Future<void>.sync(() => save(user, pending)).catchError((Object _) {
    // The current process still has the confirmed decision.
  }));
}

final _savedDecision = FutureProvider.autoDispose.family<bool?, String>(
  (ref, user) async {
    final known = ref.read(termsKnown);
    if (known.containsKey(user)) return known[user];
    final expired = Completer<bool?>();
    final timer =
        Timer(const Duration(seconds: 2), () => expired.complete(null));
    ref.onDispose(timer.cancel);
    try {
      final read = ref.read(termsReadPending);
      final saved = await Future.any([read(user), expired.future]);
      return known[user] ?? saved;
    } catch (_) {
      return known[user];
    } finally {
      timer.cancel();
    }
  },
);

final termsDecisionProvider =
    FutureProvider.autoDispose.family<TermsDecision, String>((ref, user) async {
  final current = ref.watch(sessionProvider.select((s) => s.valueOrNull?.id));
  if (current != user) return (pending: false, data: null);
  final known = ref.read(termsKnown);
  final saved = ref.watch(_savedDecision(user).future);
  final save = ref.read(termsWritePending);
  final cancel = CancelToken();
  final expired = Completer<Map<String, dynamic>?>();
  final timer = Timer(const Duration(seconds: 5), () {
    expired.complete(null);
    cancel.cancel('Tiempo de espera de términos');
  });
  ref.onDispose(() {
    timer.cancel();
    cancel.cancel();
  });
  final dio = ref.watch(apiClientProvider).dio;
  Map<String, dynamic>? data;
  try {
    final request = dio
        .get<Map<String, dynamic>>('/terms/current', cancelToken: cancel)
        .then((response) => response.data);
    data = await Future.any([request, expired.future]);
  } catch (_) {
    // A failed verification must preserve the account's last decision.
  } finally {
    timer.cancel();
  }
  if (!cancel.isCancelled &&
      data != null &&
      (data['configured'] == false ||
          data['configured'] == true && data['requires_acceptance'] is bool)) {
    final pending =
        data['configured'] == true && data['requires_acceptance'] == true;
    rememberTerms(known, save, user, pending);
    return (pending: pending, data: data);
  }
  return (pending: known[user] ?? await saved ?? false, data: null);
});

final termsGateProvider = Provider<AsyncValue<TermsDecision>>((ref) {
  final user = ref.watch(sessionProvider.select((s) => s.valueOrNull?.id));
  if (user == null) return const AsyncData((pending: false, data: null));
  final remote = ref.watch(termsDecisionProvider(user));
  if (remote.hasValue) return remote;
  final saved = ref.watch(_savedDecision(user)).valueOrNull;
  final pending = ref.read(termsKnown)[user] ?? saved;
  return pending == false
      ? const AsyncData((pending: false, data: null))
      : remote;
});

bool canOpenAfterTerms(AsyncValue<TermsDecision> gate) =>
    gate.hasValue && gate.valueOrNull?.pending == false;
