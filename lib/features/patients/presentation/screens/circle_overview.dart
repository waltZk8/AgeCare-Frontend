import 'package:dio/dio.dart';
import '../../../../core/utils/care_urgency.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../assistant/ask_about_button.dart';
import '../../../auth/presentation/providers/session_provider.dart';
import '../../../vitals/vitals_panel.dart' show vitalsRepositoryProvider;
import '../../../vitals/vitals_dashboard.dart';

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

Iterable<Map<String, dynamic>> _vitalItems(Map<String, dynamic> data) =>
    (data['items'] as List? ?? []).whereType<Map<String, dynamic>>();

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
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: doctor ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Últimos signos vitales',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            result.when(
              skipLoadingOnRefresh: false,
              skipLoadingOnReload: false,
              loading: () => const LinearProgressIndicator(),
              error: (_, __) =>
                  const Text('No pudimos consultar los signos vitales.'),
              data: (data) {
                final items = _vitalItems(data);
                final summary = data['summary'] as Map<String, dynamic>?;
                final stepsSummary = summary == null
                    ? null
                    : (summary['steps'] as Map?) ?? const {};
                final stepsDay = vitalSummaryToday(stepsSummary);
                final stepsSource =
                    stepsDay?['total'] == null ? null : stepsDay?['source'];
                final sources = {
                  for (final item in items)
                    item['type'] == 'steps' && stepsSummary != null
                        ? stepsSource
                        : item['source'],
                };
                return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (sources.contains('simulator'))
                        const Text('SIMULACIÓN · Sin interpretación clínica'),
                      if (doctor &&
                          !sources.contains('wearable') &&
                          !items.any((item) => item['source'] == 'wearable'))
                        const Text('Aún no hay lecturas del reloj.')
                      else if (items.isEmpty)
                        const Text('Todavía no hay lecturas.'),
                      VitalCardGrid(cards: [
                        for (final item in items)
                          VitalReadingCard(
                            reading: item,
                            preview: true,
                            stepsSummary:
                                item['type'] == 'steps' ? stepsSummary : null,
                            configuredThreshold: summary == null
                                ? null
                                : (summary[item['type']] as Map?)?['threshold']
                                    is Map,
                          ),
                      ]),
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
      ),
    );
  }
}

class ElderVitalsPreview extends ConsumerStatefulWidget {
  const ElderVitalsPreview({super.key, required this.patientId});
  final String patientId;

  @override
  ConsumerState<ElderVitalsPreview> createState() => _ElderVitalsPreviewState();
}

class _ElderVitalsPreviewState extends ConsumerState<ElderVitalsPreview>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _refresh() =>
      ref.invalidate(circleVitalsPreviewProvider(widget.patientId));

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(circleVitalsPreviewProvider(widget.patientId));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
          header: true,
          child: Text('Mis signos',
              style: Theme.of(context).textTheme.titleLarge)),
      result.when(
        skipLoadingOnReload: false,
        loading: () => const LinearProgressIndicator(),
        error: (_, __) =>
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('No pudimos cargar tus signos.'),
          TextButton(onPressed: _refresh, child: const Text('Reintentar')),
        ]),
        data: (data) {
          final items = _vitalItems(data);
          final summary = data['summary'] as Map<String, dynamic>?;
          final today = vitalSummaryToday(summary?['steps'] as Map?);
          final simulated = items.any((row) =>
                  row['source'] == 'simulator' &&
                  (summary == null || row['type'] != 'steps')) ||
              today?['source'] == 'simulator' && today?['total'] != null;
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (simulated)
                  const Text('SIMULACIÓN — Incluye datos de prueba.'),
                const Text(
                    'Sin validación clínica. Las referencias no son indicaciones médicas.'),
                AskVitalsSummaryButton(patientId: widget.patientId),
                VitalsDashboard(
                  patientId: widget.patientId,
                  isElder: true,
                  atHome: true,
                  legacy: summary == null,
                  summary: summary ?? const {},
                  items: items,
                ),
              ]);
        },
      ),
    ]);
  }
}

class CircleOverview extends ConsumerWidget {
  final String patientId;
  final VoidCallback? onMedication;
  final bool healthAvailable;
  const CircleOverview(
      {super.key,
      required this.patientId,
      this.onMedication,
      this.healthAvailable = true});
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
                          Text(healthAvailable
                              ? 'Revisa el plan y los horarios en Salud. El resumen no sustituye la indicación registrada.'
                              : 'El resumen no sustituye la indicación registrada.'),
                          if (data['more_doses'] == true)
                            Text(healthAvailable
                                ? 'Hay más tomas en Salud.'
                                : 'Hay más tomas programadas.'),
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
