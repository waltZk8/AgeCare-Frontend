import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/reminders/mobile_push.dart';

class PhonePushSettings extends ConsumerWidget {
  const PhonePushSettings({super.key, this.onlyPrompt = false});
  final bool onlyPrompt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final push = ref.watch(mobilePushProvider);
    if (!push.port.supported ||
        (onlyPrompt && (!push.configured || push.active))) {
      return const SizedBox.shrink();
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Avisos en el teléfono',
                style: Theme.of(context).textTheme.titleMedium),
            Semantics(
              liveRegion: true,
              child: Text(push.message ??
                  (push.active
                      ? 'Activados'
                      : push.configured
                          ? 'Desactivados'
                          : 'El envío todavía no está disponible.')),
            ),
            OutlinedButton(
              onPressed: push.busy
                  ? null
                  : () async {
                      if (push.active) {
                        await push.disable();
                        return;
                      }
                      final allow = await showDialog<bool>(
                        context: context,
                        builder: (dialog) => AlertDialog(
                          scrollable: true,
                          title: const Text('Activar avisos'),
                          content: const Text(
                              'AgeCare puede avisarte de pedidos de ayuda y novedades. La notificación no muestra información de cuidado. El teléfono puede pedirte permiso.'),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(dialog, false),
                                child: const Text('Volver')),
                            FilledButton(
                                onPressed: () => Navigator.pop(dialog, true),
                                child: const Text('Continuar')),
                          ],
                        ),
                      );
                      if (context.mounted && allow == true) await push.enable();
                    },
              child: Text(push.active ? 'Desactivar avisos' : 'Activar avisos'),
            ),
          ],
        ),
      ),
    );
  }
}
