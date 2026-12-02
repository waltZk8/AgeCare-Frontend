import '../../../core/router/section_back_scope.dart';
import 'dart:async';
import '../../../core/utils/care_urgency.dart';
import '../../../core/utils/civil_date.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/domain/enums.dart';
import '../../auth/presentation/providers/session_provider.dart';
import '../../notifications/reminder_settings.dart';
import '../../../core/providers/core_providers.dart';
import '../data/routine_repository.dart';
import 'routine_controller.dart';
import 'activity_form.dart';

final routineRepositoryProvider = Provider<RoutineRepository>(
    (ref) => ApiRoutineRepository(ref.watch(apiClientProvider)));

class RoutinePanel extends ConsumerStatefulWidget {
  final String patientId;
  final bool? medicationReminders;
  final VoidCallback onAccessLost;
  final ValueChanged<bool> onDraftChanged;
  const RoutinePanel(
      {super.key,
      required this.patientId,
      this.medicationReminders = false,
      required this.onAccessLost,
      required this.onDraftChanged});
  @override
  ConsumerState<RoutinePanel> createState() => _RoutinePanelState();
}

class _RoutinePanelState extends ConsumerState<RoutinePanel>
    with WidgetsBindingObserver {
  late final RoutineController _agenda;
  bool _formOpen = false, _dirty = false;
  RoutineActivity? _editing;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _agenda = RoutineController(
        repository: ref.read(routineRepositoryProvider),
        patientId: widget.patientId,
        onAccessLost: widget.onAccessLost);
    _agenda.addListener(_changed);
    unawaited(_agenda.load(today: true));
  }

  void _setDirty(bool value) {
    _dirty = value;
    widget.onDraftChanged(value);
  }

  void _changed() {
    if (!mounted) return;
    if (_agenda.accessLost || _agenda.restricted) {
      _formOpen = false;
      _editing = null;
      _setDirty(false);
    }
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_formOpen
          ? _agenda.recheckWhileEditing()
          : _agenda.load(requestedPage: _agenda.page));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _agenda.removeListener(_changed);
    _agenda.dispose();
    super.dispose();
  }

  void _open(RoutineActivity? activity) {
    _agenda.closeForm();
    _setDirty(false);
    setState(() {
      _editing = activity;
      _formOpen = true;
    });
  }

  Future<void> _close() async {
    if (_dirty) {
      final discard = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                  title: const Text('Descartar cambios de la actividad'),
                  content: const Text(
                      'Se descartará el borrador de este dispositivo. Si hubo un intento de guardado sin respuesta, la actividad puede estar en el servidor.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Seguir editando')),
                    TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Descartar borrador'))
                  ]));
      if (discard != true || !mounted) return;
    }
    _agenda.closeForm();
    _setDirty(false);
    setState(() {
      _formOpen = false;
      _editing = null;
    });
    await _agenda.load(requestedPage: _agenda.page);
  }

  Future<void> _pickDay() async {
    if (_agenda.day == null) return;
    final day = await showDatePicker(
        cancelText: 'Cancelar',
        confirmText: 'Aceptar',
        context: context,
        initialDate: DateTime.parse(_agenda.day!.date),
        firstDate: DateTime(2000),
        lastDate: DateTime(2100, 12, 31),
        helpText: 'Consultar agenda');
    if (day != null && mounted) await _agenda.load(date: _date(day));
  }

  String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  Future<void> _moveDay(int delta) async {
    final d = DateTime.parse(shiftCivilDate(_agenda.day!.date, delta));
    if (d.year >= 2000 && d.year <= 2100) await _agenda.load(date: _date(d));
  }

  @override
  Widget build(BuildContext context) {
    final c = _agenda;
    final day = c.day;
    final local = MaterialLocalizations.of(context);
    if (_formOpen) {
      return SectionBackHandler(
          enabled: true,
          onBack: _close,
          child: ActivityForm(
              key: ValueKey(_editing?.id ?? 'new-activity'),
              controller: c,
              date: day?.date ?? _date(DateTime.now()),
              original: _editing,
              onClose: _close,
              onDirty: _setDirty,
              onSaved: () {
                _setDirty(false);
                setState(() {
                  _editing = null;
                  _formOpen = false;
                });
              }));
    }
    return RefreshIndicator(
        onRefresh: () => c.load(requestedPage: c.page),
        child: ColoredBox(
            color: SectionTone.agenda.background(context),
            child: ListView(
                key: const Key('agenda-content'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                children: [
                  Row(children: [
                    const Icon(Icons.calendar_month_outlined),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Text('Agenda del círculo',
                            style: Theme.of(context).textTheme.headlineSmall)),
                    IconButton(
                        key: const Key('agenda-refresh'),
                        tooltip: 'Actualizar agenda',
                        onPressed:
                            c.busy ? null : () => c.load(requestedPage: c.page),
                        icon: const Icon(Icons.refresh))
                  ]),
                  const SizedBox(height: 8),
                  const Text(
                      'Horarios de Santiago de Chile. Actualiza para ver los cambios de otros integrantes.'),
                  if (ref.watch(sessionProvider).valueOrNull?.profile !=
                      RoleType.doctor)
                    ReminderSettings(widget.patientId,
                        medicationReminders: widget.medicationReminders),
                  const SizedBox(height: 16),
                  Row(children: [
                    IconButton(
                        key: const Key('agenda-previous-day'),
                        tooltip: 'Día anterior',
                        onPressed:
                            c.busy || day == null ? null : () => _moveDay(-1),
                        icon: const Icon(Icons.chevron_left)),
                    Expanded(
                        child: TextButton(
                            key: const Key('agenda-date'),
                            onPressed: c.busy || day == null ? null : _pickDay,
                            child: Text(
                                day == null
                                    ? 'Consultar fecha'
                                    : local.formatFullDate(
                                        DateTime.parse(day.date)),
                                textAlign: TextAlign.center))),
                    IconButton(
                        key: const Key('agenda-next-day'),
                        tooltip: 'Día siguiente',
                        onPressed:
                            c.busy || day == null ? null : () => _moveDay(1),
                        icon: const Icon(Icons.chevron_right))
                  ]),
                  if (day != null && !c.restricted && !c.accessLost)
                    Align(
                        alignment: Alignment.center,
                        child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 440),
                            child: Card(
                                color: SectionTone.agenda.tint(context),
                                child: IgnorePointer(
                                    ignoring: c.busy,
                                    child: CalendarDatePicker(
                                      key: ValueKey(
                                          'month-${widget.patientId}-${day.date}'),
                                      initialDate: DateTime.parse(day.date),
                                      firstDate: DateTime(2000),
                                      lastDate: DateTime(2100, 12, 31),
                                      onDateChanged: (date) =>
                                          c.load(date: _date(date)),
                                    ))))),
                  Align(
                      alignment: Alignment.center,
                      child: TextButton(
                          key: const Key('agenda-today'),
                          onPressed: c.busy ? null : () => c.load(today: true),
                          child: const Text('Ir a hoy'))),
                  if (c.loading) const LinearProgressIndicator(),
                  if (c.error != null)
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(c.error!, key: const Key('agenda-error')),
                              TextButton(
                                  onPressed: c.busy
                                      ? null
                                      : () => c.load(requestedPage: c.page),
                                  child: const Text('Reintentar'))
                            ])),
                  if (c.feedback != null)
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(c.feedback!,
                            key: const Key('agenda-feedback'))),
                  if (day != null) ...[
                    if (c.canEdit)
                      ElevatedButton.icon(
                          key: const Key('agenda-create'),
                          onPressed: c.busy ? null : () => _open(null),
                          icon: const Icon(Icons.add),
                          label: const Text('Añadir actividad')),
                    const SizedBox(height: 16),
                    if (day.activities.isEmpty && !c.loading)
                      const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                              'No hay actividades en esta fecha. Consulta otro día o añade una actividad si tu permiso lo permite.',
                              key: Key('agenda-empty'))),
                    for (final a in day.activities)
                      Card(
                          key: Key('activity-${a.id}'),
                          color: SectionTone.agenda.tint(context),
                          margin: const EdgeInsets.only(bottom: 16),
                          child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Wrap(spacing: 12, runSpacing: 6, children: [
                                      Text(a.time,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleLarge),
                                      CareTiming(
                                          date: a.date,
                                          time: a.time,
                                          done: a.done)
                                    ]),
                                    const SizedBox(height: 8),
                                    Text(a.title,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium),
                                    if (a.notes.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      Text(a.notes)
                                    ],
                                    const SizedBox(height: 12),
                                    Wrap(spacing: 8, runSpacing: 8, children: [
                                      if (a.canChangeStatus)
                                        OutlinedButton.icon(
                                            key: Key('activity-status-${a.id}'),
                                            onPressed: c.busy || c.stale
                                                ? null
                                                : () => c.setStatus(a, !a.done),
                                            icon: Icon(a.done
                                                ? Icons.undo
                                                : Icons.done),
                                            label: Text(a.done
                                                ? 'Volver a pendiente'
                                                : 'Marcar realizada')),
                                      if (a.canEdit && !a.done)
                                        TextButton.icon(
                                            key: Key('activity-edit-${a.id}'),
                                            onPressed: c.busy || c.stale
                                                ? null
                                                : () => _open(a),
                                            icon:
                                                const Icon(Icons.edit_outlined),
                                            label: const Text('Editar'))
                                    ]),
                                    if (a.done && a.canEdit)
                                      const Text(
                                          'Para editar, vuelve a pendiente.'),
                                    if (a.done &&
                                        !a.canChangeStatus &&
                                        !a.canEdit)
                                      const Text(
                                          'Esta marca fue realizada por otro integrante.'),
                                  ]))),
                    if (c.page > 1 || day.hasMore)
                      Wrap(
                          spacing: 12,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            TextButton(
                                onPressed: c.busy || c.page == 1
                                    ? null
                                    : () => c.load(requestedPage: c.page - 1),
                                child: const Text('Anterior')),
                            Text('Página ${c.page}'),
                            TextButton(
                                onPressed: c.busy || !day.hasMore
                                    ? null
                                    : () => c.load(requestedPage: c.page + 1),
                                child: const Text('Siguiente'))
                          ]),
                    const SizedBox(height: 16),
                    const Text(
                        'Una actividad marcada como realizada es un registro del usuario. No acredita administración de medicamentos.'),
                  ],
                ])));
  }
}
