import 'package:flutter/material.dart';
import '../data/routine_repository.dart';
import 'routine_controller.dart';

class ActivityForm extends StatefulWidget {
  final RoutineController controller;
  final RoutineActivity? original;
  final String date;
  final VoidCallback onClose, onSaved;
  final ValueChanged<bool> onDirty;
  const ActivityForm(
      {super.key,
      required this.controller,
      required this.date,
      this.original,
      required this.onClose,
      required this.onSaved,
      required this.onDirty});
  @override
  State<ActivityForm> createState() => _ActivityFormState();
}

class _ActivityFormState extends State<ActivityForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _title, _notes;
  late DateTime _date;
  late TimeOfDay _time;
  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.original?.title ?? '');
    _notes = TextEditingController(text: widget.original?.notes ?? '');
    _date = DateTime.parse(widget.original?.date ?? widget.date);
    final time = (widget.original?.time ?? '09:00').split(':');
    _time = TimeOfDay(hour: int.parse(time[0]), minute: int.parse(time[1]));
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  bool get _locked =>
      widget.controller.busy || widget.controller.pendingCreate != null;
  Future<void> _pickDate() async {
    final result = await showDatePicker(
        cancelText: 'Cancelar',
        confirmText: 'Aceptar',
        context: context,
        initialDate: _date,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100, 12, 31),
        helpText: 'Fecha de la actividad');
    if (mounted && result != null) {
      setState(() => _date = result);
      widget.onDirty(true);
    }
  }

  Future<void> _pickTime() async {
    final result = await showTimePicker(
        cancelText: 'Cancelar',
        confirmText: 'Aceptar',
        context: context,
        initialTime: _time,
        helpText: 'Hora de Santiago de Chile',
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
            child: child!));
    if (mounted && result != null) {
      setState(() => _time = result);
      widget.onDirty(true);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final date =
        '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';
    final time =
        '${_time.hour.toString().padLeft(2, '0')}:${_time.minute.toString().padLeft(2, '0')}';
    final saved = await widget.controller.save(
        ActivityInput(
            title: _title.text, notes: _notes.text, date: date, time: time),
        original: widget.original);
    if (mounted && saved) widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final local = MaterialLocalizations.of(context);
    return LayoutBuilder(
        builder: (context, limits) => Form(
            key: _form,
            child: Column(children: [
              Expanded(
                  child: ListView(padding: const EdgeInsets.all(20), children: [
                TextButton.icon(
                    key: const Key('agenda-close-form'),
                    onPressed: c.busy ? null : widget.onClose,
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Volver a la agenda')),
                Text(
                    widget.original == null
                        ? 'Nueva actividad'
                        : 'Editar actividad',
                    style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 8),
                const Text(
                    'Fecha y hora de Santiago de Chile, aunque tu dispositivo esté en otra zona horaria.'),
                const SizedBox(height: 20),
                TextFormField(
                    key: const Key('activity-title'),
                    controller: _title,
                    readOnly: _locked,
                    maxLength: 120,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                        labelText: 'Nombre de la actividad'),
                    onChanged: (_) => widget.onDirty(true),
                    validator: (v) => v!.trim().length < 2
                        ? 'Escribe un nombre de al menos 2 caracteres.'
                        : null),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                    key: const Key('activity-date'),
                    onPressed: _locked ? null : _pickDate,
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: Text('Fecha: ${local.formatCompactDate(_date)}')),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                    key: const Key('activity-time'),
                    onPressed: _locked ? null : _pickTime,
                    icon: const Icon(Icons.schedule),
                    label: Text(
                        'Hora: ${_time.hour.toString().padLeft(2, '0')}:${_time.minute.toString().padLeft(2, '0')}')),
                const SizedBox(height: 16),
                TextFormField(
                    key: const Key('activity-notes'),
                    controller: _notes,
                    readOnly: _locked,
                    maxLength: 1200,
                    minLines: 2,
                    maxLines: 5,
                    decoration: const InputDecoration(
                        labelText: 'Indicaciones o notas',
                        hintText: 'Opcional'),
                    onChanged: (_) => widget.onDirty(true)),
              ])),
              ConstrainedBox(
                  constraints:
                      BoxConstraints(maxHeight: limits.maxHeight * .45),
                  child: SingleChildScrollView(
                      primary: false,
                      child: SafeArea(
                          top: false,
                          child: Padding(
                              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                              child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (c.feedback != null)
                                      Padding(
                                          padding:
                                              const EdgeInsets.only(bottom: 8),
                                          child: Text(c.feedback!,
                                              key: const Key(
                                                  'activity-feedback'))),
                                    if (c.error != null) ...[
                                      Text(c.error!),
                                      TextButton(
                                          onPressed: c.busy
                                              ? null
                                              : c.recheckWhileEditing,
                                          child: const Text(
                                              'Comprobar conexión y permisos'))
                                    ],
                                    if (c.conflict)
                                      const Text(
                                          'Tus cambios no se sobrescribirán automáticamente. Vuelve a la agenda para revisar la versión actual.'),
                                    ElevatedButton(
                                        key: const Key('activity-save'),
                                        onPressed:
                                            c.busy || c.conflict || !c.canEdit
                                                ? null
                                                : _save,
                                        child: Text(c.saving
                                            ? 'Confirmando guardado…'
                                            : c.pendingCreate != null
                                                ? 'Reintentar misma creación'
                                                : 'Guardar actividad')),
                                  ]))))),
            ])));
  }
}
