import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/presentation/providers/session_provider.dart';
import '../providers/core_providers.dart';
import '../utils/request_id.dart';

/// Activos salvo que se compile con `--dart-define=ENABLE_USAGE_EVENTS=false`.
final usageEnabledProvider = Provider<bool>((_) =>
    const bool.fromEnvironment('ENABLE_USAGE_EVENTS', defaultValue: true));

/// Debe coincidir con `version` de pubspec.yaml; una prueba lo comprueba.
const _appVersion =
    String.fromEnvironment('APP_VERSION', defaultValue: '1.0.0');

String? get _platform => switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      _ => null,
    };

enum UsageFeature {
  homeTrafficLight('home_traffic_light'),
  medications('medications'),
  checkin('checkin'),
  photos('photos'),
  entertainment('entertainment'),
  aiAssistant('ai_assistant'),
  marketplace('marketplace'),
  sos('sos'),
  // Reserved until the mobile app has a music director screen.
  musicDirector('music_director');

  const UsageFeature(this.wireName);
  final String wireName;
}

typedef UsageSender = Future<void> Function(
    List<Map<String, String>> events, CancelToken cancel);

/// Best-effort, in-memory telemetry. Each retry carries the original event IDs.
class UsageQueue {
  UsageQueue(this._send);
  final UsageSender _send;
  static const batchSize = 50;
  static const interval = Duration(seconds: 10);
  final _pending = <Map<String, String>>[];
  CancelToken _cancel = CancelToken();
  Timer? _timer;
  bool _sending = false;
  int _failures = 0;

  void opened(UsageFeature feature) {
    if (_pending.length >= batchSize * 4) return;
    _pending.add({
      'event_id': newRequestId(),
      'feature': feature.wireName,
      'action': 'opened',
      if (_platform case final platform?) 'platform': platform,
      'app_version': _appVersion,
    });
    if (_sending) return;
    if (_pending.length >= batchSize && _failures == 0) {
      unawaited(_flush());
    } else {
      _schedule();
    }
  }

  void _schedule() {
    _timer ??= Timer(interval, _flush);
  }

  Future<void> _flush() async {
    _timer?.cancel();
    _timer = null;
    if (_sending || _pending.isEmpty) return;
    _sending = true;
    final cancel = _cancel;
    final batch = _pending.take(batchSize).toList();
    try {
      await _send(batch, cancel);
      if (cancel.isCancelled) return;
      _pending.removeRange(0, batch.length);
      _failures = 0;
    } on DioException catch (error) {
      if (cancel.isCancelled) return;
      final status = error.response?.statusCode;
      final retryable = status == null || status == 429 || status >= 500;
      if (!retryable || ++_failures >= 3) {
        _pending.removeRange(0, batch.length);
        _failures = 0;
      }
    } finally {
      if (!cancel.isCancelled) {
        _sending = false;
        if (_pending.length >= batchSize && _failures == 0) {
          unawaited(_flush());
        } else if (_pending.isNotEmpty) {
          _schedule();
        }
      }
    }
  }

  void clear() {
    _cancel.cancel();
    _cancel = CancelToken();
    _timer?.cancel();
    _timer = null;
    _pending.clear();
    _sending = false;
    _failures = 0;
  }
}

final usageQueueProvider = Provider<UsageQueue>((ref) {
  final dio = ref.watch(apiClientProvider).dio;
  final queue = UsageQueue((events, cancel) async {
    await dio.post('/usage/events',
        data: {'events': events}, cancelToken: cancel);
  });
  ref.listen(sessionProvider.select((value) => value.valueOrNull?.id),
      (_, __) => queue.clear());
  ref.onDispose(queue.clear);
  return queue;
});

/// La medición nunca puede impedir que una pantalla se abra.
void recordUsageOpen(WidgetRef ref, UsageFeature feature) {
  try {
    if (ref.read(usageEnabledProvider) &&
        ref.read(sessionProvider).valueOrNull != null) {
      ref.read(usageQueueProvider).opened(feature);
    }
  } catch (_) {
    // Sin cliente disponible el evento se descarta.
  }
}

class UsageScreen extends ConsumerStatefulWidget {
  const UsageScreen({super.key, required this.feature, required this.child});
  final UsageFeature feature;
  final Widget child;
  @override
  ConsumerState<UsageScreen> createState() => _UsageScreenState();
}

class _UsageScreenState extends ConsumerState<UsageScreen> {
  @override
  void initState() {
    super.initState();
    recordUsageOpen(ref, widget.feature);
  }

  @override
  void didUpdateWidget(UsageScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.feature != widget.feature) {
      recordUsageOpen(ref, widget.feature);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
