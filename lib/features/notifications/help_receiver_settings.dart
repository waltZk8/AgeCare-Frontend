import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/core_providers.dart';
import '../../core/reminders/incoming_help.dart';

final _doctors =
    FutureProvider.autoDispose.family<List<Map>, String>((ref, patient) async {
  final api = ref.watch(apiClientProvider).dio;
  final response = await withHelpTimeout((cancel) =>
      api.get<Map<String, dynamic>>('/patients/$patient/help-alerts/receivers',
          cancelToken: cancel));
  return (response.data!['items'] as List).cast<Map>();
});

class HelpReceiverSettings extends ConsumerStatefulWidget {
  const HelpReceiverSettings({super.key, required this.patient});
  final String patient;

  @override
  ConsumerState<HelpReceiverSettings> createState() =>
      _HelpReceiverSettingsState();
}

class _HelpReceiverSettingsState extends ConsumerState<HelpReceiverSettings> {
  bool _busy = false;
  String? _error;

  Future<void> _set(String membership, bool enabled) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider).dio;
      await withHelpTimeout((cancel) => api.put<void>(
          '/patients/${widget.patient}/help-alerts/receivers/$membership',
          data: {'enabled': enabled},
          cancelToken: cancel));
      if (mounted) ref.invalidate(_doctors(widget.patient));
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No pudimos confirmar el cambio. Reintenta.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Pedidos de ayuda al médico'),
        content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
                child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_error != null) Text(_error!),
                ref.watch(_doctors(widget.patient)).when(
                      loading: () => const LinearProgressIndicator(),
                      error: (_, __) => Column(children: [
                        const Text(
                            'No pudimos consultar los permisos de ayuda.'),
                        TextButton(
                            onPressed: () =>
                                ref.invalidate(_doctors(widget.patient)),
                            child: const Text('Reintentar')),
                      ]),
                      data: (doctors) => doctors.isEmpty
                          ? const Text('Este círculo no tiene médicos.')
                          : Column(children: [
                              for (final doctor in doctors)
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(doctor['name'] as String),
                                  value: doctor['enabled'] == true,
                                  onChanged: _busy
                                      ? null
                                      : (enabled) =>
                                          _set(doctor['id'] as String, enabled),
                                ),
                            ]),
                    ),
              ],
            ))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cerrar'))
        ],
      );
}
