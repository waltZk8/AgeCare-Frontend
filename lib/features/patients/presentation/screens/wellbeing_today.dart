import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../auth/presentation/providers/session_provider.dart';
import '../../domain/patient_model.dart';
import '../../../../core/utils/care_urgency.dart';

final wellbeingProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, id) async {
  final session = ref.watch(sessionProvider);
  ref.watch(careClockProvider.select(
      (now) => santiagoCivilTime(now).toIso8601String().substring(0, 10)));
  if (session.isLoading || session.valueOrNull == null) {
    throw StateError('No active session');
  }
  final cancel = CancelToken();
  ref.onDispose(cancel.cancel);
  return (await ref.read(apiClientProvider).dio.get<Map<String, dynamic>>(
          '/patients/$id/wellbeing',
          cancelToken: cancel))
      .data!;
});

class WellbeingToday extends ConsumerStatefulWidget {
  const WellbeingToday({super.key, required this.patients});
  final List<PatientModel> patients;
  @override
  ConsumerState<WellbeingToday> createState() => _WellbeingTodayState();
}

class _WellbeingTodayState extends ConsumerState<WellbeingToday>
    with WidgetsBindingObserver {
  String? _selected;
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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final id = widget.patients.any((p) => p.id == _selected)
          ? _selected
          : widget.patients.firstOrNull?.id;
      if (id != null) ref.invalidate(wellbeingProvider(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.patients.isEmpty) return const SizedBox.shrink();
    final id = widget.patients.any((p) => p.id == _selected)
        ? _selected!
        : widget.patients.first.id;
    final result = ref.watch(wellbeingProvider(id));
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Hoy · Bienestar orientativo',
                  style: Theme.of(context).textTheme.titleLarge),
              const Text(
                  'Orientativo, sin validación clínica; no reemplaza atención médica.'),
              if (widget.patients.length > 1) const SizedBox(height: 12),
              if (widget.patients.length > 1)
                DropdownButtonFormField<String>(
                    key: ValueKey(id),
                    initialValue: id,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Paciente'),
                    items: [
                      for (final p in widget.patients)
                        DropdownMenuItem(
                            value: p.id,
                            child: Text(p.fullName,
                                overflow: TextOverflow.ellipsis))
                    ],
                    onChanged: (value) => setState(() => _selected = value))
              else
                Text(widget.patients.first.fullName),
              result.when(
                  skipLoadingOnReload: false,
                  skipLoadingOnRefresh: false,
                  loading: () => const LinearProgressIndicator(),
                  error: (_, __) => const Text(
                      'Estado no disponible. No equivale a bienestar confirmado; revisa las alertas del círculo.'),
                  data: (row) {
                    final state = row['state'];
                    final color = switch (state) {
                      'green' => Colors.green,
                      'red' => Colors.red,
                      _ => Colors.amber
                    };
                    final label = switch (state) {
                      'green' => 'Verde',
                      'red' => 'Rojo',
                      'yellow' => 'Amarillo',
                      _ => 'No disponible'
                    };
                    return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Icon(Icons.circle, color: color),
                            const SizedBox(width: 8),
                            Text(label, style: const TextStyle(fontSize: 24))
                          ]),
                          for (final reason in (row['reasons'] as List? ?? []))
                            Text('$reason'),
                          Text('Día: ${row['date'] ?? ''} · America/Santiago'),
                        ]);
                  }),
              TextButton(
                  onPressed: () => ref.invalidate(wellbeingProvider(id)),
                  child: const Text('Actualizar bienestar')),
            ])));
  }
}
