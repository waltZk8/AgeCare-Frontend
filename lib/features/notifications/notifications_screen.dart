import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../console/console_flags.dart';
import '../../core/theme/app_colors.dart';
import '../../core/domain/enums.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/providers/core_providers.dart';
import '../../core/reminders/mobile_push.dart';
import '../../core/network/api_exception.dart';
import '../auth/presentation/providers/session_provider.dart';
import 'phone_push_settings.dart';

abstract interface class NoticesRepository {
  Future<Map<String, dynamic>> load(CancelToken cancel);
  Future<void> markRead(String key, CancelToken cancel);
  Future<void> markAll(CancelToken cancel);
}

class ApiNoticesRepository implements NoticesRepository {
  final Ref ref;
  ApiNoticesRepository(this.ref);
  @override
  Future<Map<String, dynamic>> load(CancelToken cancel) =>
      guardApiCall(() async => (await ref
              .read(apiClientProvider)
              .dio
              .get<Map<String, dynamic>>('/notifications', cancelToken: cancel))
          .data!);
  @override
  Future<void> markAll(CancelToken cancel) => guardApiCall(() async {
        await ref
            .read(apiClientProvider)
            .dio
            .post('/notifications/read-all', cancelToken: cancel);
      });

  @override
  Future<void> markRead(String key, CancelToken cancel) =>
      guardApiCall(() async {
        await ref.read(apiClientProvider).dio.post('/notifications/read',
            data: {'key': key}, cancelToken: cancel);
      });
}

final noticesRepositoryProvider =
    Provider<NoticesRepository>((ref) => ApiNoticesRepository(ref));
final noticesFeedProvider =
    FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  final session = ref.watch(sessionProvider);
  if (session.isLoading || session.valueOrNull == null) {
    return {'items': [], 'unread': 0};
  }
  final cancel = CancelToken();
  ref.onDispose(cancel.cancel);
  final data = await ref.watch(noticesRepositoryProvider).load(cancel);
  final doctor = session.valueOrNull?.profile == RoleType.doctor;
  final rows = (data['items'] as List? ?? []).where((item) {
    if (item is! Map || item['view'] != 'chat' || _helpKey(item['key'])) {
      return true;
    }
    final context = item['patient_context'];
    return !doctor && !(context is Map && context['role'] == 'doctor');
  }).toList();
  if (rows.length == (data['items'] as List? ?? []).length) return data;
  return {
    ...data,
    'items': rows,
    'unread': rows.where((row) => row is Map && row['read'] != true).length
  };
});

bool _helpKey(Object? key) =>
    key is String && RegExp(r'^help:[0-9a-f-]{36}$').hasMatch(key);

/// Only known internal destinations are allowed; server never supplies a URL.
String? noticeDestination(Map<String, dynamic> item, {RoleType? profile}) {
  final member = item['patient_context'];
  final key = item['key'];
  if (item['help_response'] == true && key is String && _helpKey(key)) {
    final context = item['patient_context'];
    final patient = context is Map ? context['patient_id'] : null;
    return Uri(
            path: '/help/respond/${key.substring(5)}',
            queryParameters: patient is String &&
                    RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(patient)
                ? {'circle': patient}
                : null)
        .toString();
  }
  if (item['view'] == 'chat' && member is Map && member['role'] == 'doctor') {
    return null;
  }
  final context = item['patient_context'];
  if (context is Map) {
    final id = context['patient_id'];
    if (id is! String || !RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id)) {
      return null;
    }
    if ((profile == RoleType.elder || context['role'] == 'elder') &&
        const {'calendar', 'dose_alerts', 'care_notes', 'documents', 'vitals'}
            .contains(item['view'])) {
      return '/patients/$id';
    }
    if (item['view'] == 'dose_alerts') return '/patients/$id/dose-alerts';
    final section = switch (item['view']) {
      'chat' => 'chat',
      'calendar' => 'health',
      'routine' => 'agenda',
      'photos' => 'photos',
      _ => 'record'
    };
    return '/patients/$id?section=$section';
  }
  return switch (item['view']) {
    'marketplace' => '/marketplace',
    'support' => consoleScreensEnabled ? '/support' : null,
    'account' => '/invitation',
    _ => null
  };
}

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});
  @override
  ConsumerState<NotificationsScreen> createState() => _NoticesState();
}

class _NoticesState extends ConsumerState<NotificationsScreen>
    with WidgetsBindingObserver {
  final _cancel = CancelToken();
  String? _busy, _error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancel.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(noticesFeedProvider);
    }
  }

  Future<void> _markAll() async {
    if (_busy != null) return;
    final user = ref.read(sessionProvider).valueOrNull?.id;
    setState(() {
      _busy = 'all';
      _error = null;
    });
    try {
      await ref.read(noticesRepositoryProvider).markAll(_cancel);
      if (!mounted || user != ref.read(sessionProvider).valueOrNull?.id) return;
      ref.invalidate(noticesFeedProvider);
      // Quitar los avisos del teléfono es secundario: ya quedaron leídos.
      unawaited(ref
          .read(mobilePushProvider)
          .clearSystemInbox()
          .catchError((Object _) {}));
    } catch (_) {
      if (mounted && user == ref.read(sessionProvider).valueOrNull?.id) {
        _error = 'No pudimos marcar tus avisos. Inténtalo de nuevo.';
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  String _details(BuildContext context, Map<String, dynamic> item) {
    final date = DateTime.tryParse('${item['created_at']}')?.toLocal();
    final local = MaterialLocalizations.of(context);
    final patient = item['patient_context'];
    return [
      if (item['body'] case final String body when body.isNotEmpty) body,
      if (patient is Map && patient['full_name'] is String)
        patient['full_name'],
      if (date != null)
        '${local.formatCompactDate(date)} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(date))}',
      item['read'] == true ? 'Leído' : 'Sin leer',
    ].join('\n');
  }

  Future<void> _open(Map<String, dynamic> item) async {
    if (_busy != null) return;
    final user = ref.read(sessionProvider).valueOrNull?.id;
    setState(() {
      _busy = item['key'] as String;
      _error = null;
    });
    try {
      // Server revalidates visibility before writing read state. If access was
      // removed, no navigation or clinical content is exposed by this feed.
      await ref.read(noticesRepositoryProvider).markRead(_busy!, _cancel);
      if (!mounted || user != ref.read(sessionProvider).valueOrNull?.id) return;
      ref.invalidate(noticesFeedProvider);
      final destination = noticeDestination(item,
          profile: ref.read(sessionProvider).valueOrNull?.profile);
      if (destination != null) {
        await context.push(destination);
      }
    } catch (e) {
      if (mounted && user == ref.read(sessionProvider).valueOrNull?.id) {
        _error = e is ApiException
            ? e.message
            : 'No pudimos comprobar este aviso. Actualiza e inténtalo de nuevo.';
        ref.invalidate(noticesFeedProvider);
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final feed = ref.watch(noticesFeedProvider);
    final background = SectionTone.joy.background(context);
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
          backgroundColor: background,
          title: const Text('Avisos'),
          actions: [
            IconButton(
                tooltip: 'Actualizar avisos',
                onPressed: () => ref.invalidate(noticesFeedProvider),
                icon: const Icon(Icons.refresh))
          ]),
      body: SafeArea(
          child: Center(
              child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: feed.when(
          skipLoadingOnRefresh: false,
          skipLoadingOnReload: false,
          loading: () => const CircularProgressIndicator(),
          error: (_, __) =>
              ListView(padding: const EdgeInsets.all(20), children: [
            const PhonePushSettings(),
            const Text('No pudimos actualizar tus avisos.'),
            TextButton(
                onPressed: () => ref.invalidate(noticesFeedProvider),
                child: const Text('Reintentar'))
          ]),
          data: (data) {
            final items = (data['items'] as List? ?? [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
            return ListView(padding: const EdgeInsets.all(20), children: [
              const Text('Novedades de tus círculos',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
              const Text(
                  'Aquí puedes revisar los avisos de tus círculos. AgeCare no es un servicio de emergencias.'),
              const PhonePushSettings(),
              const SizedBox(height: 12),
              Text(data['scope'] as String? ?? ''),
              OutlinedButton(
                  onPressed: _busy != null ? null : _markAll,
                  child: const Text('Marcar todas como leídas')),
              if (_error != null)
                Semantics(liveRegion: true, child: Text(_error!)),
              if (items.isEmpty)
                const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No tienes avisos disponibles.')),
              for (final item in items)
                Card(
                    color: item['read'] == true
                        ? null
                        : SectionTone.joy.strongTint(context),
                    child: ListTile(
                      key: Key('notice-${item['key']}'),
                      leading: Icon(item['read'] == true
                          ? Icons.drafts_outlined
                          : Icons.mark_email_unread_outlined),
                      title: Text(
                          item['title'] as String? ?? 'Novedad en AgeCare'),
                      subtitle: Text(_details(context, item)),
                      trailing: _busy == item['key']
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator())
                          : const Icon(Icons.chevron_right),
                      onTap: _busy != null ? null : () => _open(item),
                    )),
            ]);
          },
        ),
      ))),
    );
  }
}
