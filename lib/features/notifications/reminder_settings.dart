import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/reminders/reminder_service.dart';

class ReminderSettings extends ConsumerStatefulWidget {
  const ReminderSettings(this.patientId,
      {super.key, this.keyPrefix = 'local', this.medicationReminders = false});
  final String patientId, keyPrefix;
  final bool? medicationReminders;

  @override
  ConsumerState<ReminderSettings> createState() => _ReminderSettingsState();
}

class _ReminderSettingsState extends ConsumerState<ReminderSettings>
    with WidgetsBindingObserver {
  late final ReminderService _service;
  late final StreamSubscription<void> _changes;
  ReminderStatus? _status;
  bool _busy = false, _readError = false;
  int _readRevision = 0;
  String? _actionError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _service = ref.read(reminderServiceProvider);
    _changes = _service.changes.listen((_) => unawaited(_read()));
    unawaited(_read());
  }

  @override
  void didUpdateWidget(ReminderSettings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.patientId != widget.patientId) {
      _status = null;
      _readError = false;
      _actionError = null;
      unawaited(_read());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_read());
  }

  Future<void> _read() async {
    final revision = ++_readRevision;
    try {
      final status = await _service.status(widget.patientId);
      if (mounted && revision == _readRevision) {
        setState(() {
          _status = status;
          _readError = false;
        });
      }
    } catch (_) {
      if (mounted && revision == _readRevision) {
        setState(() {
          _status = null;
          _readError = true;
        });
      }
    }
  }

  Future<void> _change(bool enabled) async {
    if (!enabled) {
      final receivesMedication =
          _status?.medications ?? widget.medicationReminders;
      final activity = receivesMedication == true
          ? 'tomas, actividades y controles'
          : receivesMedication == false
              ? 'actividades y controles'
              : 'los recordatorios disponibles para tu círculo';
      final proceed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: const Text('Activar recordatorios'),
          content: Text('El teléfono te recordará revisar $activity a su hora '
              'cuando estén disponibles. Puede pedirte permiso para mostrar avisos.'),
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
    await _perform(() async {
      if (enabled) {
        await _service.disable(widget.patientId);
      } else {
        await _service.enable(widget.patientId);
      }
    }, enabled ? 'No pudimos confirmar la desactivación.' : null);
  }

  Future<void> _perform(Future<void> Function() action, String? error) async {
    setState(() {
      _busy = true;
      _actionError = null;
    });
    var failed = false;
    try {
      await action();
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) {
        await _read();
        if (mounted) {
          setState(() {
            _busy = false;
            if (failed) {
              _actionError = error ??
                  (_status?.enabled == false
                      ? 'No pudimos activar los recordatorios. Intenta de nuevo.'
                      : null);
            }
          });
        }
      }
    }
  }

  String? _scheduleMessage(ReminderStatus status) {
    if (!status.enabled || status.permitted != true) return null;
    if (status.updated == false) {
      return status.scheduled == 0
          ? 'Aún no pudimos programarlos. Se reintentará al volver a la app.'
          : 'No pudimos actualizar la programación. Se reintentará al volver a la app.';
    }
    if (status.scheduled == 0 && status.updated == true) {
      return status.limited
          ? 'El cupo se ocupó con recordatorios más próximos.'
          : 'No hay recordatorios programados para este período.';
    }
    if (status.scheduled == 0) {
      return 'La programación se comprobará al volver a la app.';
    }
    return null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_changes.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    if (status == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(_readError
                ? 'No pudimos comprobar los recordatorios.'
                : 'Comprobando recordatorios…'),
          ),
          if (_readError)
            TextButton(onPressed: _read, child: const Text('Reintentar')),
        ],
      );
    }
    final message = _actionError ?? _scheduleMessage(status);
    final heading = switch ((
      status.enabled,
      status.permitted,
      status.scheduled,
      status.updated
    )) {
      (false, false, _, _) =>
        'Recordatorios desactivados. El teléfono tiene los avisos bloqueados.',
      (false, _, _, _) => 'Recordatorios desactivados',
      (true, false, _, _) =>
        'Recordatorios activados, pero no van a sonar sin permiso.',
      (true, null, _, _) =>
        'Recordatorios activados. No pudimos comprobar el permiso.',
      (true, true, null, _) =>
        'Recordatorios activados. No pudimos comprobar la programación.',
      (true, true, 0, false) =>
        'Recordatorios activados, pero aún no van a sonar.',
      (true, true, 0, _) => 'Recordatorios activados, sin alarmas pendientes.',
      _ => 'Recordatorios activados',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(liveRegion: true, child: Text(heading)),
        if (status.scheduled != null)
          Text('Recordatorios programados: ${status.scheduled}.',
              key: Key('${widget.keyPrefix}-local-reminders-status')),
        if ((status.medications ?? widget.medicationReminders) == false)
          const Text('Este perfil no recibe recordatorios de medicamentos.'),
        if (message != null)
          Semantics(
            liveRegion: true,
            child: Text(message),
          ),
        OutlinedButton.icon(
          key: Key(
              '${widget.keyPrefix}-${status.enabled ? 'disable' : 'enable'}-reminders'),
          onPressed: _busy ? null : () => _change(status.enabled),
          icon: const Icon(Icons.alarm_outlined),
          label: Text(status.enabled
              ? 'Desactivar recordatorios'
              : 'Activar recordatorios'),
        ),
        if (status.enabled && status.permitted == false)
          TextButton(
            onPressed: _busy
                ? null
                : () => _perform(_service.openNotificationSettings,
                    'No pudimos abrir los ajustes de avisos.'),
            child: const Text('Abrir ajustes de notificaciones'),
          ),
        if (status.permitted == null || status.scheduled == null)
          TextButton(
              onPressed: _busy ? null : _read, child: const Text('Reintentar')),
        if (status.enabled &&
            status.permitted == true &&
            status.exact == false) ...[
          const Text('El teléfono puede retrasar estos recordatorios.'),
          TextButton(
            onPressed: _busy
                ? null
                : () => _perform(() async {
                      await _service.exactAllowed(ask: true);
                      await _service.reconcile(widget.patientId);
                    }, 'No pudimos actualizar la hora exacta de los recordatorios.'),
            child: const Text('Permitir hora exacta'),
          ),
        ],
      ],
    );
  }
}
