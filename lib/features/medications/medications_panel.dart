import '../../core/theme/action_feedback_layout.dart';
import '../../core/theme/section_widgets.dart';
import '../../core/router/section_back_scope.dart';
import 'prescription_scan.dart';
import '../../core/diagnostics/usage_events.dart';
import 'dart:async';
import '../../core/utils/care_urgency.dart';
import '../assistant/ask_about_button.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/network/api_exception.dart';
import '../../core/reminders/reminder_service.dart';
import '../../core/domain/enums.dart';
import '../auth/presentation/providers/session_provider.dart';
import '../notifications/reminder_settings.dart';
import '../../core/providers/core_providers.dart';
import '../../core/utils/request_id.dart';
import '../../core/utils/civil_date.dart';

abstract interface class MedicationRepository {
  Future<Map<String, dynamic>> load(
      String patient, bool doses, String? date, int page, CancelToken cancel);
  Future<void> save(String patient, Map<String, dynamic> input, String? id,
      CancelToken cancel);
  Future<void> log(Map<String, dynamic> dose, String status, String reason,
      CancelToken cancel);
  Future<void> discontinue(
      String patient, Map<String, dynamic> plan, CancelToken cancel);
  Future<void> membership(String patient, CancelToken cancel);
}

final medicationRepositoryProvider =
    Provider<MedicationRepository>((ref) => ApiMedicationRepository(ref));

class ApiMedicationRepository implements MedicationRepository {
  final Ref ref;
  ApiMedicationRepository(this.ref);
  @override
  Future<Map<String, dynamic>> load(
          String p, bool doses, String? date, int page, CancelToken c) =>
      guardApiCall(() async => (await ref
              .read(apiClientProvider)
              .dio
              .get<Map<String, dynamic>>(
                  '/patients/$p/${doses ? 'doses' : 'medications'}',
                  queryParameters: {
                    'page': page,
                    if (doses && date != null) 'on': date
                  },
                  cancelToken: c))
          .data!);
  @override
  Future<void> save(
          String p, Map<String, dynamic> input, String? id, CancelToken c) =>
      guardApiCall(() async {
        final api = ref.read(apiClientProvider).dio;
        if (id == null) {
          await api.post('/patients/$p/medications',
              data: input, cancelToken: c);
        } else {
          await api.patch('/patients/$p/medications/$id',
              data: input, cancelToken: c);
        }
      });
  @override
  Future<void> log(Map<String, dynamic> dose, String status, String reason,
          CancelToken c) =>
      guardApiCall(() async {
        await ref.read(apiClientProvider).dio.post(
            '/doses/${dose['dose_id']}/log',
            data: {
              'status': status,
              'reason': reason,
              'version': dose['version']
            },
            cancelToken: c);
      });
  @override
  Future<void> discontinue(
          String p, Map<String, dynamic> plan, CancelToken c) =>
      guardApiCall(() async {
        await ref.read(apiClientProvider).dio.post(
            '/patients/$p/medications/${plan['medication_id']}/discontinue',
            data: {'version': plan['version']},
            cancelToken: c);
      });
  @override
  Future<void> membership(String p, CancelToken c) => guardApiCall(() async {
        await ref
            .read(apiClientProvider)
            .dio
            .get('/patients/$p', cancelToken: c);
      });
}

class MedicationsPanel extends ConsumerStatefulWidget {
  final String patientId;
  final bool openDoses;
  final ValueChanged<bool>? onDosesChanged;
  final bool? medicationReminders;
  final VoidCallback onAccessLost;
  final ValueChanged<bool> onDraftChanged;
  const MedicationsPanel(
      {super.key,
      required this.patientId,
      this.openDoses = false,
      this.onDosesChanged,
      this.medicationReminders = false,
      required this.onAccessLost,
      required this.onDraftChanged});
  @override
  ConsumerState<MedicationsPanel> createState() => _MedicationState();
}

class _MedicationState extends ConsumerState<MedicationsPanel>
    with WidgetsBindingObserver {
  final _cancel = CancelToken();
  late final MedicationRepository _repo;
  Map<String, dynamic>? _data, _original, _pending;
  PrescriptionDraft? _prescription;
  String? _reminderMessage;
  String? _message, _date;
  int _page = 1;
  bool _busy = false,
      _doses = false,
      _form = false,
      _dirty = false,
      _review = false,
      _lost = false;
  @override
  void initState() {
    super.initState();
    recordUsageOpen(ref, UsageFeature.medications);
    _doses = widget.openDoses;
    _repo = ref.read(medicationRepositoryProvider);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancel.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  void _draft(bool v) {
    _dirty = v;
    widget.onDraftChanged(v);
  }

  Future<void> _error(Object e) async {
    if (!mounted) return;
    if (e is ApiException && [401, 403, 404].contains(e.statusCode)) {
      _data = null;
      try {
        await _repo.membership(widget.patientId, _cancel);
        if (!mounted) return;
        unawaited(_syncReminders());
        _message =
            'No está disponible este módulo o permiso. Actualiza el listado antes de continuar.';
      } catch (check) {
        if (!mounted) return;
        if (check is ApiException && [403, 404].contains(check.statusCode)) {
          try {
            await ref.read(reminderServiceProvider).disable(widget.patientId);
          } catch (_) {
            if (mounted) {
              _reminderMessage =
                  'No pudimos retirar los recordatorios. Revisa los avisos del teléfono.';
            }
          }
          if (!mounted) return;
          _lost = true;
          _original = null;
          _pending = null;
          _form = false;
          _draft(false);
          widget.onAccessLost();
        } else {
          _message = 'No pudimos comprobar el acceso. Reintenta con conexión.';
        }
      }
    } else {
      _message = e is ApiException && e.statusCode >= 400 && e.statusCode < 500
          ? e.message
          : 'No pudimos confirmar la operación. Actualiza antes de repetirla.';
    }
  }

  Future<void> _load() async {
    if (_busy || _lost) return;
    setState(() {
      _busy = true;
      _data = null;
    });
    try {
      final data =
          await _repo.load(widget.patientId, _doses, _date, _page, _cancel);
      if (!mounted) return;
      if (data['timezone'] != null && data['timezone'] != 'America/Santiago') {
        throw const FormatException('Zona no compatible');
      }
      _data = data;
      if (_doses) _date = data['date'] as String;
      unawaited(_syncReminders());
    } catch (e) {
      await _error(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _syncReminders() async {
    try {
      await ref.read(reminderServiceProvider).reconcile(widget.patientId);
    } catch (_) {
      // The reminder control reports the stored preference and last update.
    }
  }

  Future<bool> _canLeave() async {
    if (!_dirty) return true;
    return await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
                    title: const Text('Hay cambios sin guardar'),
                    content: const Text(
                        'Se descartará el borrador. Un guardado sin respuesta puede haberse realizado.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Seguir aquí')),
                      TextButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Revisar listado'))
                    ])) ??
        false;
  }

  Future<void> _close() async {
    if (!await _canLeave() || !mounted) return;
    _draft(false);
    setState(() {
      _form = false;
      _original = null;
      _prescription = null;
      _pending = null;
      _review = false;
      _message = null;
    });
    await _load();
  }

  Future<void> _switch(bool doses) async {
    if (_busy || !await _canLeave() || !mounted) return;
    _draft(false);
    if (widget.onDosesChanged != null) {
      widget.onDosesChanged!(doses);
      return;
    }
    setState(() {
      _form = false;
      _pending = null;
      _original = null;
      _review = false;
      _doses = doses;
      _page = 1;
      _date = null;
      _message = null;
    });
    await _load();
  }

  Future<void> _scanPrescription() async {
    if (_busy || _data?['can_edit'] != true) return;
    final patient = widget.patientId;
    final draft = await Navigator.of(context).push<PrescriptionDraft>(
        MaterialPageRoute(builder: (_) => const PrescriptionScanScreen()));
    if (!mounted || draft == null || widget.patientId != patient) return;
    await _load();
    if (!mounted || _data?['can_edit'] != true) return;
    setState(() {
      _prescription = draft;
      _original = null;
      _pending = null;
      _review = false;
      _form = true;
      _message = null;
    });
    _draft(true);
  }

  Future<void> _save(Map<String, dynamic> values) async {
    // OCR uses the same confirmed, idempotent save path as manual entry.
    if (_busy || _review || _data?['can_edit'] != true) return;
    final payload = _pending ??
        {
          ...values,
          if (_original == null) 'client_id': newRequestId(),
          if (_original != null) 'version': _original!['version']
        };
    if (_original == null) _pending = payload;
    setState(() {
      _busy = true;
      _message = null;
    });
    bool saved = false;
    try {
      await _repo.save(widget.patientId, payload,
          _original?['medication_id'] as String?, _cancel);
      if (!mounted) return;
      saved = true;
      _pending = null;
      _form = false;
      _prescription = null;
      _original = null;
      _draft(false);
      _message = 'Plan de medicamento guardado.';
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException && [400, 422, 429].contains(e.statusCode)) {
        _pending = null;
      } else if (_original != null ||
          e is ApiException && e.statusCode == 409) {
        _review = true;
      }
      _message = null;
      await _error(e);
      if (_pending != null && !_review) {
        _message =
            'Guardado sin confirmar. Reintenta el mismo envío para evitar duplicados o vuelve al listado para revisarlo.';
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (saved && mounted) await _load();
  }

  Future<void> _log(Map<String, dynamic> dose, String status) async {
    if (_busy) return;
    final text = await showDialog<String>(
        context: context,
        builder: (context) => _DoseDialog(dose: dose, status: status));
    if (!mounted || text == null) return;
    setState(() => _busy = true);
    try {
      await _repo.log(dose, status, text, _cancel);
      if (mounted) _message = 'Registro guardado.';
    } catch (e) {
      await _error(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && !_lost) await _load();
  }

  Future<void> _stop(Map<String, dynamic> plan) async {
    if (_busy) return;
    final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Descontinuar registro del plan'),
                content: const Text(
                    'Solo si existe una indicación vigente que lo justifique. Se cancelarán las tomas futuras pendientes y se conservará el historial. La app no recomienda suspender tratamientos.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancelar')),
                  TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Descontinuar registro'))
                ]));
    if (!mounted || yes != true) return;
    setState(() => _busy = true);
    try {
      await _repo.discontinue(widget.patientId, plan, _cancel);
    } catch (e) {
      await _error(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && !_lost) await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_form) {
      return SectionBackHandler(
          enabled: true,
          onBack: _close,
          child: MedicationForm(
              date: _data?['date'] as String? ?? '',
              key: ValueKey(_original?['medication_id'] ?? 'new'),
              original: _original,
              suggestion: _prescription?.fields,
              reviewText: _prescription?.raw,
              locked: _busy ||
                  _pending != null ||
                  _review ||
                  _data?['can_edit'] != true,
              busy: _busy,
              canSave: !_busy && !_review && _data?['can_edit'] == true,
              message: _message,
              onSave: _save,
              onClose: _close,
              onDirty: () => _draft(true),
              retry: _pending != null));
    }
    final items = (_data?['items'] as List?) ?? [];
    return ActionFeedbackLayout(
      message: _message,
      messageKey: const Key('med-feedback'),
      detail: _reminderMessage,
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Row(children: [
          Expanded(
              child: SectionHeading(
                  title: 'Medicamentos',
                  icon: Icons.medication_outlined,
                  tone: SectionTone.health,
                  compact: true)),
          IconButton(
              key: const Key('med-refresh'),
              tooltip: 'Actualizar medicamentos',
              onPressed: _busy ? null : _load,
              icon: const Icon(Icons.refresh))
        ]),
        const Text(
            'Transcribe únicamente indicaciones existentes. AgeCare no prescribe ni calcula dosis. Horarios de Santiago de Chile.'),
        Wrap(spacing: 12, children: [
          ChoiceChip(
              key: const Key('med-plan-tab'),
              label: const Text('Plan'),
              selected: !_doses,
              onSelected: _busy ? null : (_) => _switch(false)),
          ChoiceChip(
              key: const Key('med-doses-tab'),
              label: const Text('Tomas del día'),
              selected: _doses,
              onSelected: _busy ? null : (_) => _switch(true))
        ]),
        if (_busy) const LinearProgressIndicator(),
        if (_data == null && !_busy)
          TextButton(onPressed: _load, child: const Text('Reintentar')),
        if (!_doses && _data?['can_edit'] == true)
          ElevatedButton.icon(
              key: const Key('med-create'),
              onPressed: _busy
                  ? null
                  : () {
                      setState(() {
                        _original = null;
                        _prescription = null;
                        _pending = null;
                        _review = false;
                        _form = true;
                        _message = null;
                      });
                    },
              icon: const Icon(Icons.add),
              label: const Text('Registrar medicamento')),
        if (!_doses && _data?['can_edit'] == true)
          OutlinedButton.icon(
              key: const Key('med-scan'),
              onPressed: _busy ? null : _scanPrescription,
              icon: const Icon(Icons.document_scanner),
              label: const Text('Digitalizar receta con cámara')),
        const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
                'Los avisos locales recuerdan revisar la agenda. No son alarmas clínicas ni alertas críticas.',
                key: Key('med-reminders-status'))),
        if (ref.watch(sessionProvider).valueOrNull?.profile != RoleType.doctor)
          ReminderSettings(widget.patientId,
              keyPrefix: 'med',
              medicationReminders:
                  (_data?['can_receive_medication_reminders'] as bool?) ??
                      (_data?['can_record_doses'] as bool?) ??
                      widget.medicationReminders),
        if (_doses && _date != null)
          Row(children: [
            IconButton(
                key: const Key('med-day-before'),
                tooltip: 'Día anterior',
                onPressed: _busy ? null : () => _move(-1),
                icon: const Icon(Icons.chevron_left)),
            Expanded(
                child: Text(
                    MaterialLocalizations.of(context)
                        .formatFullDate(DateTime.parse(_date!)),
                    textAlign: TextAlign.center)),
            IconButton(
                key: const Key('med-day-after'),
                tooltip: 'Día siguiente',
                onPressed: _busy ? null : () => _move(1),
                icon: const Icon(Icons.chevron_right))
          ]),
        if (_data != null && items.isEmpty && !_busy)
          Text(
              _doses
                  ? 'No hay tomas programadas para esta fecha.'
                  : 'No hay medicamentos registrados.',
              key: const Key('med-empty')),
        for (final raw in items)
          if (raw is Map<String, dynamic>)
            Card(
                key: Key('med-${raw[_doses ? 'dose_id' : 'medication_id']}'),
                child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(raw['name'] as String,
                              style: Theme.of(context).textTheme.titleLarge),
                          Text('Dosis indicada: ${raw['dose']}'),
                          if ((raw['instructions'] as String).isNotEmpty)
                            Text(raw['instructions'] as String),
                          AskAboutButton(
                              patientId: widget.patientId,
                              kind: 'medication',
                              id: raw[_doses ? 'dose_id' : 'medication_id'],
                              label: raw['name'] as String),
                          if (_doses) ...[
                            if (_date != null &&
                                ['pending', 'taken'].contains(raw['status']))
                              CareTiming(
                                  date: _date!,
                                  time: raw['time'],
                                  medication: true,
                                  done: raw['status'] == 'taken'),
                            Text('${raw['time']} — ${switch (raw['status']) {
                              'taken' => 'Administrada',
                              'omitted' => 'Omitida',
                              _ => 'Pendiente'
                            }}'),
                            if ((raw['reason'] as String).isNotEmpty)
                              Text('Motivo: ${raw['reason']}'),
                            if (raw['can_log'] == true)
                              Wrap(spacing: 12, children: [
                                ElevatedButton(
                                    key: Key('dose-taken-${raw['dose_id']}'),
                                    onPressed:
                                        _busy ? null : () => _log(raw, 'taken'),
                                    child:
                                        const Text('Registrar administrada')),
                                OutlinedButton(
                                    key: Key('dose-omitted-${raw['dose_id']}'),
                                    onPressed: _busy
                                        ? null
                                        : () => _log(raw, 'omitted'),
                                    child: const Text('Registrar omitida'))
                              ])
                          ] else ...[
                            Text(
                                'Horarios: ${(raw['times'] as List).join(', ')}'),
                            Text(
                                'Vigencia: ${raw['start_date']} — ${raw['end_date'] ?? 'Sin fecha final'}'),
                            Text(
                                'Días: ${(raw['days_of_week'] as List).map((d) => [
                                      'Lun',
                                      'Mar',
                                      'Mié',
                                      'Jue',
                                      'Vie',
                                      'Sáb',
                                      'Dom'
                                    ][d as int]).join(', ')}'),
                            if (raw['discontinued'] == true)
                              const Text(
                                  'Descontinuado; historial conservado.'),
                            if (_data?['can_edit'] == true &&
                                raw['discontinued'] != true)
                              Wrap(spacing: 12, children: [
                                TextButton(
                                    key:
                                        Key('med-edit-${raw['medication_id']}'),
                                    onPressed: _busy
                                        ? null
                                        : () {
                                            setState(() {
                                              _original = raw;
                                              _pending = null;
                                              _review = false;
                                              _form = true;
                                              _message = null;
                                            });
                                          },
                                    child: const Text('Editar medicamento')),
                                TextButton(
                                    onPressed: _busy ? null : () => _stop(raw),
                                    child: const Text('Descontinuar registro'))
                              ])
                          ]
                        ]))),
        if (_data != null && (_page > 1 || _data!['has_more'] == true))
          Wrap(spacing: 12, children: [
            TextButton(
                onPressed: _busy || _page == 1
                    ? null
                    : () {
                        _page--;
                        _load();
                      },
                child: const Text('Anterior')),
            Text('Página $_page'),
            TextButton(
                key: const Key('med-page-next'),
                onPressed: _busy || _data!['has_more'] != true
                    ? null
                    : () {
                        _page++;
                        _load();
                      },
                child: const Text('Siguiente'))
          ]),
      ]),
    );
  }

  void _move(int days) {
    _date = shiftCivilDate(_date!, days);
    _page = 1;
    _load();
  }
}

class MedicationForm extends StatefulWidget {
  final Map<String, dynamic>? suggestion;
  final String? reviewText;
  final Map<String, dynamic>? original;
  final String date;
  final bool locked, busy, canSave, retry;
  final String? message;
  final Future<void> Function(Map<String, dynamic>) onSave;
  final VoidCallback onClose, onDirty;
  const MedicationForm(
      {super.key,
      this.original,
      this.suggestion,
      this.reviewText,
      required this.date,
      required this.locked,
      required this.busy,
      required this.canSave,
      required this.retry,
      this.message,
      required this.onSave,
      required this.onClose,
      required this.onDirty});
  @override
  State<MedicationForm> createState() => _MedicationFormState();
}

class _MedicationFormState extends State<MedicationForm> {
  late final TextEditingController name, dose, notes, times, start, end;
  late Set<int> days;
  @override
  void initState() {
    super.initState();
    final p = widget.original ?? widget.suggestion;
    name = TextEditingController(text: p?['name'] as String?);
    dose = TextEditingController(text: p?['dose'] as String?);
    notes = TextEditingController(text: p?['instructions'] as String?);
    times = TextEditingController(
        text: p == null ? '09:00' : (p['times'] as List).join(', '));
    start =
        TextEditingController(text: p?['start_date'] as String? ?? widget.date);
    end = TextEditingController(text: p?['end_date'] as String?);
    days = p == null
        ? {0, 1, 2, 3, 4, 5, 6}
        : (p['days_of_week'] as List).cast<int>().toSet();
  }

  @override
  void dispose() {
    for (final c in [name, dose, notes, times, start, end]) {
      c.dispose();
    }
    super.dispose();
  }

  String? localError;
  Future<void> _save() async {
    final hours = times.text.split(',').map((t) => t.trim()).toList();
    bool validDate(String v) {
      final d = DateTime.tryParse(v);
      return d != null && d.toIso8601String().substring(0, 10) == v;
    }

    if (name.text.trim().isEmpty ||
        dose.text.trim().isEmpty ||
        hours.isEmpty ||
        hours.length > 8 ||
        hours.toSet().length != hours.length ||
        hours.any((h) => !RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(h)) ||
        days.isEmpty ||
        !validDate(start.text) ||
        end.text.isNotEmpty &&
            (!validDate(end.text) || end.text.compareTo(start.text) < 0)) {
      setState(() =>
          localError = 'Revisa nombre, dosis, horarios HH:MM, días y fechas.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => localError = null);
    await widget.onSave({
      'name': name.text.trim(),
      'dose': dose.text.trim(),
      'instructions': notes.text.trim(),
      'times': hours,
      'days_of_week': days.toList()..sort(),
      'start_date': start.text,
      'end_date': end.text.isEmpty ? null : end.text
    });
  }

  Future<void> _pick(TextEditingController c) async {
    final d = await showDatePicker(
        cancelText: 'Cancelar',
        confirmText: 'Aceptar',
        context: context,
        initialDate: DateTime.tryParse(c.text) ?? DateTime.now(),
        firstDate: DateTime(2000),
        lastDate: DateTime(2100, 12, 31));
    if (mounted && d != null) {
      setState(() => c.text = d.toIso8601String().substring(0, 10));
      widget.onDirty();
    }
  }

  Widget field(String key, String label, TextEditingController c, int max,
          {int lines = 1, String? help}) =>
      TextField(
          key: Key(key),
          controller: c,
          readOnly: widget.locked,
          maxLength: max,
          maxLines: lines,
          decoration: InputDecoration(
              labelText: label, helperText: help, helperMaxLines: 4),
          onChanged: (_) => widget.onDirty());
  @override
  Widget build(BuildContext context) => Column(children: [
        TextButton(
            key: const Key('med-close'),
            onPressed: widget.busy ? null : widget.onClose,
            child: const Text('Volver al plan')),
        Expanded(
            child: ListView(padding: const EdgeInsets.all(20), children: [
          Text(
              widget.original == null
                  ? 'Nuevo medicamento'
                  : 'Editar medicamento',
              style: Theme.of(context).textTheme.headlineSmall),
          const Text(
              'Copia la indicación recibida. Este formulario no valida si un tratamiento es clínicamente adecuado.'),
          if (widget.reviewText != null) ...[
            const Text('Sugerencia automática, revisar con el médico'),
            const Text('Lectura orientativa, sin validación clínica.'),
            const Text(
                'Revisa nombre, dosis y horarios. Selecciona días y fechas; no se deducen del texto. Solo Guardar plan creará el medicamento.'),
            SelectableText(widget.reviewText!),
          ],
          const SizedBox(height: 12),
          field('med-name', 'Medicamento', name, 120),
          const SizedBox(height: 12),
          field('med-dose', 'Dosis de la receta', dose, 120),
          const SizedBox(height: 12),
          field('med-notes', 'Indicaciones', notes, 1200, lines: 3),
          const SizedBox(height: 12),
          field('med-times', 'Horarios', times, 55,
              help: 'Formato de 24 horas. Sepáralos con comas.'),
          Wrap(spacing: 6, children: [
            for (int i = 0; i < 7; i++)
              FilterChip(
                  label: Text(
                      ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'][i]),
                  selected: days.contains(i),
                  onSelected: widget.locked
                      ? null
                      : (v) {
                          setState(() {
                            v ? days.add(i) : days.remove(i);
                          });
                          widget.onDirty();
                        })
          ]),
          OutlinedButton(
              key: const Key('med-start'),
              onPressed: widget.locked ? null : () => _pick(start),
              child: Text('Inicio: ${start.text}')),
          OutlinedButton(
              key: const Key('med-end'),
              onPressed: widget.locked ? null : () => _pick(end),
              child: Text(
                  'Fin: ${end.text.isEmpty ? 'Sin fecha final' : end.text}')),
          if (end.text.isNotEmpty)
            TextButton(
                onPressed: widget.locked
                    ? null
                    : () {
                        setState(() => end.clear());
                        widget.onDirty();
                      },
                child: const Text('Quitar fecha final')),
        ])),
        ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 130),
            child: SingleChildScrollView(
                primary: false,
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(localError ?? widget.message ?? '',
                        key: const Key('med-form-feedback'))))),
        SafeArea(
            top: false,
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                        key: const Key('med-save'),
                        onPressed: widget.canSave ? _save : null,
                        child: Text(widget.busy
                            ? 'Confirmando guardado…'
                            : widget.retry
                                ? 'Reintentar mismo registro'
                                : 'Guardar medicamento')))))
      ]);
}

class _DoseDialog extends StatefulWidget {
  final Map<String, dynamic> dose;
  final String status;
  const _DoseDialog({required this.dose, required this.status});
  @override
  State<_DoseDialog> createState() => _DoseDialogState();
}

class _DoseDialogState extends State<_DoseDialog> {
  final reason = TextEditingController();
  bool invalid = false;
  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: Text(widget.status == 'taken'
              ? 'Confirmar administración'
              : 'Registrar omisión'),
          content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
                '${widget.dose['name']} — ${widget.dose['dose']}\nRegistra solo lo que realmente ocurrió. Este registro no se modificará desde esta pantalla.'),
            if (widget.status == 'omitted') const SizedBox(height: 12),
            if (widget.status == 'omitted')
              TextField(
                  key: const Key('dose-reason'),
                  controller: reason,
                  maxLength: 500,
                  decoration: InputDecoration(
                      labelText: 'Motivo',
                      errorText: invalid ? 'Indica un motivo.' : null)),
          ])),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar')),
            TextButton(
                key: const Key('dose-confirm'),
                onPressed: () {
                  if (widget.status == 'omitted' &&
                      reason.text.trim().isEmpty) {
                    setState(() => invalid = true);
                    return;
                  }
                  Navigator.pop(context, reason.text.trim());
                },
                child: const Text('Confirmar registro'))
          ]);
}
