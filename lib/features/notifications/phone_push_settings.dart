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
        (onlyPrompt &&
            (push.active || (!push.configured && !push.preferred)))) {
      return const SizedBox.shrink();
    }
    final status = push.permissionBlocked
        ? 'Avisos bloqueados en los ajustes del teléfono.'
        : push.unavailable
            ? 'El envío todavía no está disponible.'
            : push.message ??
                (push.active
                    ? 'Activados'
                    : push.preferred || push.busy
                        ? 'Comprobando los avisos…'
                        : push.configured
                            ? 'Desactivados'
                            : 'El envío todavía no está disponible.');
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
              child: Text(status),
            ),
            if (push.permissionBlocked) ...[
              if (push.message != null) Text(push.message!),
              OutlinedButton(
                onPressed: () async {
                  try {
                    await push.port.openNotificationSettings();
                  } catch (_) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content:
                            Text('No pudimos abrir los ajustes de avisos.')));
                  }
                },
                child: const Text('Abrir ajustes de notificaciones'),
              ),
            ] else
              OutlinedButton(
                onPressed: push.busy || (!push.preferred && !push.configured)
                    ? null
                    : () async {
                        if (push.preferred) {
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
                        if (context.mounted && allow == true) {
                          await push.enable();
                        }
                      },
                child: Text(
                    push.preferred ? 'Desactivar avisos' : 'Activar avisos'),
              ),
          ],
        ),
      ),
    );
  }
}
