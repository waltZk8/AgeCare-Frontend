import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/reminders/reminder_service.dart';

class ReminderSettings extends ConsumerStatefulWidget {
  const ReminderSettings(this.patientId, {super.key, this.keyPrefix = 'local'});
  final String patientId, keyPrefix;

  @override
  ConsumerState<ReminderSettings> createState() => _ReminderSettingsState();
}

class _ReminderSettingsState extends ConsumerState<ReminderSettings> {
  bool _busy = false, _enabled = false;
  bool? _exact;
  String? _message;

  @override
  void initState() {
    super.initState();
    unawaited(_restore());
  }

  Future<bool?> _restorePreference() async {
    try {
      final enabled =
          await ref.read(reminderServiceProvider).enabled(widget.patientId);
      if (mounted) {
        setState(() {
          _enabled = enabled;
          if (!enabled) _exact = null;
        });
      }
      return enabled;
    } catch (_) {
      return null;
    }
  }

  Future<void> _restore() async {
    if (await _restorePreference() != true || !mounted) return;
    try {
      final exact = await ref.read(reminderServiceProvider).exactAllowed();
      if (mounted && _enabled) setState(() => _exact = exact);
    } catch (_) {
      // El estado de hora exacta es independiente de la preferencia.
    }
  }

  Future<void> _change({bool exact = false}) async {
    final disabling = _enabled && !exact;
    if (!_enabled && !exact) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: const Text('Activar recordatorios'),
          content: const Text(
              'El teléfono te recordará revisar tomas, actividades y controles a su hora cuando estén disponibles. Puede pedirte permiso para mostrar avisos.'),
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
      if (!mounted || proceed != true) return;
    }
    setState(() => _busy = true);
    try {
      final service = ref.read(reminderServiceProvider);
      if (disabling) {
        await service.disable(widget.patientId);
        if (mounted) {
          setState(() {
            _enabled = false;
            _message = 'Recordatorios desactivados.';
          });
        }
        return;
      }
      if (exact) await service.exactAllowed(ask: true);
      final result =
          await service.enable(widget.patientId, askPermission: !exact);
      if (mounted) {
        setState(() {
          _enabled = result.permitted;
          _exact = result.exact;
          _message = result.permitted
              ? '${result.scheduled} recordatorios programados.'
              : 'El teléfono tiene desactivado el permiso de avisos.';
        });
      }
    } catch (_) {
      final saved = await _restorePreference();
      if (mounted) {
        final String message;
        if (disabling) {
          message =
              'No pudimos confirmar la desactivación de los recordatorios.';
        } else if (saved == true) {
          message = exact
              ? 'Los recordatorios siguen activados. No pudimos actualizar su programación y se reintentará al volver a la app.'
              : 'Los recordatorios quedaron activados. Aún no pudimos programarlos. Se reintentará al volver a la app.';
        } else {
          message =
              'No pudimos activar los recordatorios. Revisa la conexión y los permisos.';
        }
        setState(() {
          _message = message;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
            key: Key(
                '${widget.keyPrefix}-${_enabled ? 'disable' : 'enable'}-reminders'),
            onPressed: _busy ? null : () => _change(),
            icon: const Icon(Icons.alarm_outlined),
            label: Text(_enabled
                ? 'Desactivar recordatorios'
                : 'Activar recordatorios'),
          ),
          if (_message != null)
            Semantics(
              liveRegion: true,
              child: Text(_message!,
                  key: Key('${widget.keyPrefix}-local-reminders-status')),
            ),
          if (_enabled && _exact == false) ...[
            const Text('El teléfono puede retrasar estos recordatorios.'),
            TextButton(
                onPressed: _busy ? null : () => _change(exact: true),
                child: const Text('Permitir hora exacta')),
          ],
        ],
      );
}
