import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers/core_providers.dart';
import '../../core/reminders/care_alarm.dart';
import '../../core/reminders/reminder_service.dart';
import '../auth/presentation/providers/session_provider.dart';
import '../patients/presentation/providers/patients_providers.dart';
import 'phone_setup_screen.dart';

typedef _Item = ({
  DateTime? at,
  String? agenda,
  Map<String, dynamic>? dose,
  String? error
});

final _unavailable = (
  at: null,
  agenda: null,
  dose: null,
  error: 'Este recordatorio ya no está disponible para esta cuenta.'
);

final _alarmDetails =
    FutureProvider.autoDispose.family<List<_Item>, String>((ref, batch) async {
  final session = ref.watch(sessionProvider);
  final owner = session.valueOrNull;
  if (session.isLoading || session.hasError || owner?.canUseCircle != true) {
    return [_unavailable];
  }
  final reminders = ref.watch(reminderServiceProvider);
  final api = ref.watch(apiClientProvider);
  final patients = ref.watch(patientsRepositoryProvider);
  final accessible = <String, Future<bool>>{};
  final ids = batch.split(',').map(int.tryParse).whereType<int>().toSet();
  return Future.wait(ids.take(120).map((id) async {
    if (id == AndroidCareAlarms.testId) {
      return (
        at: null,
        agenda: null,
        dose: null,
        error: 'Esta fue una prueba de alarma.'
      );
    }
    try {
      final target = await reminders.target(id, owner!.id);
      if (target == null) return _unavailable;
      if (target.entry.kind == CareAlarmKind.activity) {
        final allowed = await accessible.putIfAbsent(target.patient, () async {
          final patient = await patients.getPatient(target.patient);
          return receivesPhoneNotices(patient.role);
        });
        if (!allowed) return _unavailable;
        return (
          at: target.entry.at,
          agenda: '/patients/${target.patient}?section=agenda',
          dose: null,
          error: null
        );
      }
      if (target.entry.kind != CareAlarmKind.dose) return _unavailable;
      final response = await api.dio
          .get<Map<String, dynamic>>('/doses/${target.entry.reference}');
      return (
        at: target.entry.at,
        agenda: null,
        dose: response.data!,
        error: null
      );
    } on DioException catch (error) {
      if ([403, 404].contains(error.response?.statusCode)) return _unavailable;
      final offline = <DioExceptionType>{
        DioExceptionType.connectionError,
        DioExceptionType.connectionTimeout,
        DioExceptionType.receiveTimeout,
        DioExceptionType.sendTimeout,
      }.contains(error.type);
      return (
        at: null,
        agenda: null,
        dose: null,
        error: offline
            ? 'Sin conexión. No pudimos comprobar este recordatorio.'
            : 'No pudimos consultar este recordatorio. Intenta de nuevo.'
      );
    } catch (_) {
      return (
        at: null,
        agenda: null,
        dose: null,
        error: 'No pudimos consultar este recordatorio. Intenta de nuevo.'
      );
    }
  }));
});

class CareAlarmOpenScreen extends ConsumerWidget {
  const CareAlarmOpenScreen(this.batch, {super.key});
  final String batch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final details = ref.watch(_alarmDetails(batch));
    return Scaffold(
      appBar: AppBar(title: const Text('Recordatorios')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            details.when(
              skipLoadingOnRefresh: false,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, __) =>
                  const Text('No pudimos abrir los recordatorios.'),
              data: (items) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (items.isEmpty)
                    const Text('Este recordatorio ya no está disponible.'),
                  for (final item in items) _card(context, item),
                ],
              ),
            ),
            if (details.hasError ||
                (details.valueOrNull?.any((item) => item.error != null) ??
                    false))
              OutlinedButton(
                onPressed: () => ref.invalidate(_alarmDetails(batch)),
                child: const Text('Reintentar'),
              ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () =>
                  context.canPop() ? context.pop() : context.go('/shell'),
              child: const Text('Volver'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card(BuildContext context, _Item item) {
    final dose = item.dose;
    final agenda = item.agenda;
    final time = dose?['time'] as String? ??
        (item.at == null
            ? null
            : MaterialLocalizations.of(context).formatTimeOfDay(
                TimeOfDay.fromDateTime(item.at!.toLocal()),
                alwaysUse24HourFormat: true,
              ));
    final status = dose?['reminder_status'] as String?;
    final message = switch (status) {
      'recorded' => 'Esta toma ya fue registrada.',
      'suspended' => 'El medicamento fue suspendido.',
      'cancelled' => 'Este horario fue cancelado.',
      _ => null,
    };
    final theme = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (time != null) Text('Hora programada $time'),
          if (item.error != null) Text(item.error!),
          if (agenda != null) ...[
            Text('Actividad de cuidado', style: theme.titleLarge),
            OutlinedButton(
              onPressed: () => context.push(agenda),
              child: const Text('Abrir agenda'),
            ),
          ],
          if (dose != null) ...[
            Text(dose['name'] as String, style: theme.headlineSmall),
            if (message != null)
              Text(message, style: theme.titleLarge)
            else ...[
              Text(dose['dose'] as String, style: theme.titleLarge),
              if ((dose['instructions'] as String).isNotEmpty)
                Text(dose['instructions'] as String, style: theme.titleLarge),
            ],
          ],
        ]),
      ),
    );
  }
}
