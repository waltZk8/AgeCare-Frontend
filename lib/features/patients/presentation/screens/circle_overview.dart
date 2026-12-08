import 'package:dio/dio.dart';
import '../../../../core/utils/care_urgency.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../auth/presentation/providers/session_provider.dart';
import '../../../vitals/vitals_panel.dart';

final circleOverviewProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, id) async {
  final session = ref.watch(sessionProvider);
  if (session.isLoading || session.valueOrNull == null) {
    throw StateError('No active session');
  }
  final cancel = CancelToken();
  ref.onDispose(cancel.cancel);
  return guardApiCall(() async => (await ref
          .read(apiClientProvider)
          .dio
          .get<Map<String, dynamic>>('/patients/$id/overview',
              cancelToken: cancel))
      .data!);
});

final circleVitalsPreviewProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, id) async {
  final session = ref.watch(sessionProvider);
  if (session.isLoading || session.valueOrNull == null) return {};
  final cancel = CancelToken();
  ref.onDispose(cancel.cancel);
  return ref.watch(vitalsRepositoryProvider).load(id, false, 1, cancel);
});

class CircleVitalsPreview extends ConsumerWidget {
  final String patientId;
  final VoidCallback onTap;
  final bool doctor;
  const CircleVitalsPreview(
      {super.key,
      required this.patientId,
      required this.onTap,
      this.doctor = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(circleVitalsPreviewProvider(patientId));
    final theme = Theme.of(context);
    if (doctor) return _doctorPreview(context, ref, result);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                    child: Text('Monitoreo de prueba',
                        style: theme.textTheme.titleMedium)),
                const Icon(Icons.chevron_right),
              ]),
              Text(((result.valueOrNull?['items'] as List?) ?? []).any((row) =>
                      row is Map &&
                      (row['source'] == 'manual' ||
                          row['source'] == 'wearable'))
                  ? 'Entrada sin verificar · Sin interpretación clínica'
                  : 'SIMULACIÓN · Sin interpretación clínica'),
              const SizedBox(height: 8),
              result.when(
                skipLoadingOnRefresh: false,
                skipLoadingOnReload: false,
                loading: () => const LinearProgressIndicator(),
                error: (_, __) =>
                    const Text('No se pudo consultar el monitoreo.'),
                data: (data) {
                  final items = (data['items'] as List? ?? []).whereType<Map>();
                  if (items.isEmpty) {
                    return const Text('Sin muestras de prueba.');
                  }
                  return Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    children: [
                      for (final (kind, label) in const [
                        ('heart_rate', 'Ritmo cardíaco'),
                        ('spo2', 'SpO₂'),
                      ])
                        _metric(
                            context,
                            label,
                            items
                                .where((item) => item['type'] == kind)
                                .firstOrNull),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _doctorPreview(BuildContext context, WidgetRef ref,
      AsyncValue<Map<String, dynamic>> result) {
    final local = MaterialLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Últimos signos vitales',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          result.when(
            loading: () => const LinearProgressIndicator(),
            error: (_, __) =>
                const Text('No pudimos consultar los signos vitales.'),
            data: (data) {
              final items = (data['items'] as List? ?? []).whereType<Map>();
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!items.any((item) => item['source'] == 'wearable'))
                      const Text('Aún no hay lecturas del reloj.'),
                    for (final item in items)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  '${vitalLabel(item['type'].toString())}: ${item['value']} ${item['unit']}',
                                  style:
                                      Theme.of(context).textTheme.titleMedium),
                              Text(vitalSourceLabel(item['source'])),
                              if (DateTime.tryParse(
                                      item['measured_at'].toString())
                                  case final measured?)
                                Text(
                                    '${local.formatCompactDate(measured.toLocal())} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(measured.toLocal()), alwaysUse24HourFormat: true)}'),
                              if (item['out_of_range'] == true)
                                Text('Fuera de rango',
                                    style: TextStyle(color: colors.error)),
                            ]),
                      ),
                  ]);
            },
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
              onPressed: () =>
                  ref.invalidate(circleVitalsPreviewProvider(patientId)),
              icon: const Icon(Icons.refresh),
              label: const Text('Actualizar signos'),
            ),
            TextButton(
                onPressed: onTap,
                child: const Text('Ver monitoreo e historial')),
          ]),
        ]),
      ),
    );
  }

  Widget _metric(BuildContext context, String label, Map? item) => DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label),
              Text(
                  item == null
                      ? 'Sin muestra'
                      : '${item['value']} ${item['unit']}',
                  style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
        ),
      );
}

class CircleOverview extends ConsumerWidget {
  final String patientId;
  final VoidCallback? onMedication;
  const CircleOverview({super.key, required this.patientId, this.onMedication});
  @override
  Widget build(BuildContext context, WidgetRef ref) => !AppConfig
          .hasMobileApiExtensions
      ? const SizedBox.shrink()
      : ref.watch(circleOverviewProvider(patientId)).when(
            skipLoadingOnRefresh: false,
            skipLoadingOnReload: false,
            loading: () => const Padding(
                padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
            error: (_, __) => Card(
                child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                              'No pudimos actualizar el resumen de este círculo.'),
                          TextButton(
                              onPressed: () => ref.invalidate(
                                  circleOverviewProvider(patientId)),
                              child: const Text('Actualizar resumen')),
                        ]))),
            data: (data) {
              final activities = data['activities'] as List? ?? [];
              final doses = data['doses'] as List? ?? [];
              final control = data['next_control'] as Map?;
              // El icono viaja en una pastilla del color de su sección.
              Widget card(String title, IconData icon, List<Widget> children,
                      {Color? color, SectionTone tone = SectionTone.chat}) =>
                  Card(
                      color: color,
                      child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Align(
                                    alignment: AlignmentDirectional.centerStart,
                                    child: DecoratedBox(
                                        decoration: BoxDecoration(
                                            color: tone.tint(context),
                                            borderRadius:
                                                BorderRadius.circular(12)),
                                        child: Padding(
                                            padding: const EdgeInsets.all(8),
                                            child: Icon(icon, size: 26)))),
                                const SizedBox(height: 8),
                                Text(title,
                                    style:
                                        Theme.of(context).textTheme.titleLarge),
                                const SizedBox(height: 8),
                                ...children,
                              ])));
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Tu círculo hoy · ${data['date'] ?? ''}',
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    if (data['agenda_available'] == true)
                      card(
                          'Actividades pendientes',
                          Icons.calendar_month_outlined,
                          tone: SectionTone.agenda,
                          [
                            if (activities.isEmpty)
                              const Text(
                                  'No hay actividades pendientes registradas para hoy.'),
                            for (final item in activities) ...[
                              Text(
                                  '${item['activity_time']} · ${item['title']}'),
                              CareTiming(
                                  date: data['date'] ?? '',
                                  time: item['activity_time']),
                            ],
                            if (data['more_activities'] == true)
                              const Text(
                                  'Hay más actividades. Consulta Agenda.'),
                          ]),
                    card(
                        'Medicamentos por revisar',
                        Icons.medication_outlined,
                        tone: SectionTone.health,
                        [
                          if (doses.isEmpty)
                            const Text(
                                'No hay tomas pendientes en la programación disponible para hoy.'),
                          for (final dose in doses) ...[
                            CareTiming(
                                date: data['date'] ?? '',
                                time: dose['time'],
                                medication: true),
                            Text(
                                '${dose['time']} · ${dose['name']} · ${dose['dose']}'),
                          ],
                          const Text(
                              'Revisa el plan y los horarios en Salud. El resumen no sustituye la indicación registrada.'),
                          if (data['more_doses'] == true)
                            const Text('Hay más tomas en Salud.'),
                          if (onMedication != null)
                            TextButton.icon(
                              onPressed: onMedication,
                              icon: const Icon(Icons.chevron_right),
                              label: const Text('Ver tomas del día'),
                            ),
                        ],
                        color: onMedication != null
                            ? Theme.of(context).colorScheme.primaryContainer
                            : null),
                    card(
                        'Próximo control registrado',
                        Icons.event_note_outlined,
                        tone: SectionTone.photos,
                        [
                          if (control != null)
                            CareTiming(date: control['date']),
                          Text(control == null
                              ? 'No hay controles futuros registrados.'
                              : '${control['date']} · ${control['notes']}'),
                        ]),
                    Text(data['scope'] as String? ?? ''),
                    Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                            onPressed: () => ref
                                .invalidate(circleOverviewProvider(patientId)),
                            child: const Text('Actualizar resumen'))),
                    const Divider(height: 32),
                  ]);
            },
          );
}
