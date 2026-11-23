import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;

enum DiagnosticKind { apiError, frameworkError, platformError }

/// Operational metadata only. Never accepts an exception, payload or URL.
/// Bounded in memory; no uploads, provider accounts, files or external SDK.
class AppDiagnostics {
  static final _events = Queue<Map<String, Object>>();
  static List<Map<String, Object>> get events => List.unmodifiable(_events);
  static void clear() => _events.clear();
  static void record(DiagnosticKind kind, {int? status, String? requestId}) {
    final event = Map<String, Object>.unmodifiable({
      'at': DateTime.now().toUtc().toIso8601String(),
      'kind': kind.name,
      if (status != null && status >= 0 && status <= 599) 'status': status,
      if (requestId != null &&
          RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
              .hasMatch(requestId))
        'request_id': requestId,
    });
    _events.addLast(event);
    while (_events.length > 60) {
      _events.removeFirst();
    }
    developer.log(jsonEncode(event), name: 'agecare.diagnostics');
  }
}
