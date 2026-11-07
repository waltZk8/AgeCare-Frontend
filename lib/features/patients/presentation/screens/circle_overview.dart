import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../auth/presentation/providers/session_provider.dart';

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

class CircleOverview extends ConsumerWidget {
  final String patientId;
  const CircleOverview({super.key, required this.patientId});
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(circleOverviewProvider(patientId))
      .when(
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
                          onPressed: () =>
                              ref.invalidate(circleOverviewProvider(patientId)),
                          child: const Text('Actualizar resumen')),
                    ]))),
        data: (data) {
          final activities = data['activities'] as List? ?? [];
          final doses = data['doses'] as List? ?? [];
          final control = data['next_control'] as Map?;
          Widget card(String title, IconData icon, List<Widget> children) =>
              Card(
                  child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Icon(icon, size: 30),
                            const SizedBox(height: 8),
                            Text(title,
                                style: Theme.of(context).textTheme.titleLarge),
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
                      'Actividades pendientes', Icons.calendar_month_outlined, [
                    if (activities.isEmpty)
                      const Text(
                          'No hay actividades pendientes registradas para hoy.'),
                    for (final item in activities)
                      Text('${item['activity_time']} · ${item['title']}'),
                    if (data['more_activities'] == true)
                      const Text('Hay más actividades. Consulta Agenda.'),
                  ]),
                card('Medicamentos por revisar', Icons.medication_outlined, [
                  if (doses.isEmpty)
                    const Text(
                        'No hay tomas pendientes en la programación disponible para hoy.'),
                  for (final dose in doses)
                    Text('${dose['time']} · ${dose['name']} · ${dose['dose']}'),
                  const Text(
                      'Revisa el plan y los horarios en Salud. El resumen no sustituye la indicación registrada.'),
                  if (data['more_doses'] == true)
                    const Text('Hay más tomas en Salud.'),
                ]),
                card('Próximo control registrado', Icons.event_note_outlined, [
                  Text(control == null
                      ? 'No hay controles futuros registrados.'
                      : '${control['date']} · ${control['notes']}'),
                ]),
                Text(data['scope'] as String? ?? ''),
                Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                        onPressed: () =>
                            ref.invalidate(circleOverviewProvider(patientId)),
                        child: const Text('Actualizar resumen'))),
                const Divider(height: 32),
              ]);
        },
      );
}
