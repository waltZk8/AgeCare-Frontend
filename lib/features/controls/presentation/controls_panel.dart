import '../../../core/theme/section_widgets.dart';
import 'clinical_files_panel.dart';
import '../../../core/router/section_back_scope.dart';
import 'dart:async';
import '../../assistant/ask_about_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/core_providers.dart';
import '../data/controls_repository.dart';
import 'controls_controller.dart';

final controlsRepositoryProvider = Provider<ControlsRepository>(
    (ref) => ApiControlsRepository(ref.watch(apiClientProvider)));

class ControlsPanel extends ConsumerStatefulWidget {
  final String patientId;
  final VoidCallback onAccessLost;
  final ValueChanged<bool> onDraftChanged;
  const ControlsPanel(
      {super.key,
      required this.patientId,
      required this.onAccessLost,
      required this.onDraftChanged});
  @override
  ConsumerState<ControlsPanel> createState() => _ControlsPanelState();
}

class _ControlsPanelState extends ConsumerState<ControlsPanel>
    with WidgetsBindingObserver {
  late final ControlsController c;
  bool _open = false, _dirty = false;
  CareControl? _original;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    c = ControlsController(
        repository: ref.read(controlsRepositoryProvider),
        patientId: widget.patientId,
        onAccessLost: widget.onAccessLost);
    c.addListener(_changed);
    unawaited(c.load());
  }

  void _changed() {
    if (!mounted) return;
    if (c.accessLost) {
      _open = false;
      _original = null;
      _draft(false);
    }
    setState(() {});
  }

  void _draft(bool dirty) {
    _dirty = dirty;
    widget.onDraftChanged(dirty);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(c.load(requestedPage: c.page));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    c.removeListener(_changed);
    c.dispose();
    super.dispose();
  }

  void _edit(CareControl? original) {
    c.closeForm();
    _draft(false);
    setState(() {
      _open = true;
      _original = original;
    });
  }

  Future<void> _close() async {
    if (_dirty) {
      final discard = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                  title: const Text('Descartar borrador del control'),
                  content: const Text(
                      'Si el guardado quedó sin confirmar, el control puede estar registrado. Revisa el listado antes de volver a crearlo.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Seguir aquí')),
                    TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Revisar listado'))
                  ]));
      if (!mounted || discard != true) return;
    }
    c.closeForm();
    _draft(false);
    setState(() {
      _open = false;
      _original = null;
    });
    unawaited(c.load());
  }

  Future<void> _files(CareControl item) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) =>
            ClinicalFilesPanel(patient: widget.patientId, record: item.id)));
    if (mounted) unawaited(c.load(requestedPage: c.page));
  }

  Future<void> _delete(CareControl item) async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Eliminar registro'),
                content: const Text(
                    'Se eliminarán el registro y todos sus adjuntos.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancelar')),
                  TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Eliminar'))
                ]));
    if (mounted && yes == true) await c.delete(item);
  }

  @override
  Widget build(BuildContext context) {
    if (_open) {
      return SectionBackHandler(
          enabled: true,
          onBack: _close,
          child: ControlForm(
              key: ValueKey(_original?.id ?? 'new-control'),
              controller: c,
              original: _original,
              onDirty: _draft,
              onClose: _close,
              onSaved: () {
                _draft(false);
                setState(() {
                  _open = false;
                  _original = null;
                });
              }));
    }
    final data = c.data;
    final local = MaterialLocalizations.of(context);
    return RefreshIndicator(
        onRefresh: () => c.load(requestedPage: c.page),
        child: ListView(
            key: const Key('controls-list'),
            padding: const EdgeInsets.all(20),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              Row(children: [
                Expanded(
                    child: SectionHeading(
                        title: data?.clinicalLog == true
                            ? 'Bitácora clínica'
                            : 'Salud y controles',
                        icon: Icons.medical_services_outlined,
                        tone: SectionTone.health,
                        compact: true)),
                IconButton(
                    key: const Key('controls-refresh'),
                    tooltip: 'Actualizar controles',
                    onPressed:
                        c.busy ? null : () => c.load(requestedPage: c.page),
                    icon: const Icon(Icons.refresh))
              ]),
              const SizedBox(height: 8),
              const Text(
                  'Registros compartidos del círculo, de más recientes a más antiguos. No sustituyen una evaluación médica ni un servicio de urgencias.'),
              const SizedBox(height: 16),
              if (data?.clinicalLog == true)
                DropdownButtonFormField<String>(
                  key: const Key('controls-kind-filter'),
                  initialValue: c.kind ?? 'all',
                  decoration:
                      const InputDecoration(labelText: 'Filtrar por tipo'),
                  items: [
                    const DropdownMenuItem(
                        value: 'all', child: Text('Todos los tipos')),
                    for (final entry in controlKinds.entries)
                      DropdownMenuItem(
                          value: entry.key, child: Text(entry.value))
                  ],
                  onChanged: c.busy
                      ? null
                      : (value) => c.filter(value == 'all' ? null : value),
                ),
              if (c.loading) const LinearProgressIndicator(),
              if (c.error != null) ...[
                Text(c.error!, key: const Key('controls-error')),
                TextButton(
                    onPressed:
                        c.busy ? null : () => c.load(requestedPage: c.page),
                    child: const Text('Reintentar'))
              ],
              if (c.feedback != null) Text(c.feedback!),
              if (data != null) ...[
                if (c.canEdit)
                  ElevatedButton.icon(
                      key: const Key('control-create'),
                      onPressed: c.busy ? null : () => _edit(null),
                      icon: const Icon(Icons.add),
                      label: Text(data.clinicalLog
                          ? 'Añadir registro'
                          : 'Registrar control'))
                else
                  const Text(
                      'Puedes consultar los controles. Tu permiso en este círculo es de solo lectura.'),
                const SizedBox(height: 16),
                if (data.items.isEmpty)
                  const Text('Todavía no hay controles registrados.',
                      key: Key('controls-empty')),
                for (final item in data.items)
                  Card(
                      key: Key('control-${item.id}'),
                      child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                    local.formatFullDate(
                                        DateTime.parse(item.date)),
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium),
                                const SizedBox(height: 12),
                                if (data.clinicalLog) ...[
                                  Text(controlKinds[item.kind] ?? 'Control'),
                                  Text(
                                      'Autor: ${item.authorName ?? "Sin autor"}'),
                                  if (item.editedAt != null)
                                    Text(
                                        'Editado por ${item.editedBy ?? "Sin autor"} · ${DateTime.tryParse(item.editedAt!)?.toLocal() ?? item.editedAt}'),
                                ],
                                Text(item.notes),
                                AskAboutButton(
                                    patientId: widget.patientId,
                                    kind: 'document',
                                    id: item.id,
                                    label: 'registro del ${item.date}'),
                                if (data.clinicalLog)
                                  TextButton.icon(
                                      onPressed: () => _files(item),
                                      icon: const Icon(Icons.attach_file),
                                      label: const Text('Adjuntos')),
                                if (item.canDelete == true)
                                  TextButton(
                                      key: Key('control-delete-${item.id}'),
                                      onPressed:
                                          c.busy ? null : () => _delete(item),
                                      child: const Text('Eliminar registro')),
                                if (c.canEdit && item.canEdit != false)
                                  Align(
                                      alignment: Alignment.centerLeft,
                                      child: TextButton.icon(
                                          key: Key('control-edit-${item.id}'),
                                          onPressed:
                                              c.busy ? null : () => _edit(item),
                                          icon: const Icon(Icons.edit_outlined),
                                          label: const Text('Editar control')))
                              ]))),
                if (c.page > 1 || data.hasMore)
                  Wrap(
                      spacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TextButton(
                            key: const Key('controls-previous'),
                            onPressed: c.busy || c.page == 1
                                ? null
                                : () => c.load(requestedPage: c.page - 1),
                            child: const Text('Anterior')),
                        Text('Página ${c.page}'),
                        TextButton(
                            key: const Key('controls-next'),
                            onPressed: c.busy || !data.hasMore
                                ? null
                                : () => c.load(requestedPage: c.page + 1),
                            child: const Text('Siguiente'))
                      ])
              ]
            ]));
  }
}

class ControlForm extends StatefulWidget {
  final ControlsController controller;
  final CareControl? original;
  final VoidCallback onClose, onSaved;
  final ValueChanged<bool> onDirty;
  const ControlForm(
      {super.key,
      required this.controller,
      this.original,
      required this.onClose,
      required this.onSaved,
      required this.onDirty});
  @override
  State<ControlForm> createState() => _ControlFormState();
}

class _ControlFormState extends State<ControlForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _notes;
  late DateTime _date;
  late String _kind;
  @override
  void initState() {
    super.initState();
    _notes = TextEditingController(text: widget.original?.notes ?? '');
    _kind = widget.original?.kind ?? 'control';
    _date = DateTime.parse(widget.original?.date ??
        DateTime.now().toIso8601String().substring(0, 10));
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final result = await showDatePicker(
        cancelText: 'Cancelar',
        confirmText: 'Aceptar',
        context: context,
        initialDate: _date,
        firstDate: DateTime(_date.year < 2000 ? _date.year : 2000),
        lastDate: DateTime(_date.year > 2100 ? _date.year : 2100, 12, 31),
        helpText: 'Fecha del control');
    if (mounted && result != null) {
      setState(() => _date = result);
      widget.onDirty(true);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final date =
        '${_date.year.toString().padLeft(4, '0')}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';
    if (await widget.controller
            .save(date, _notes.text, original: widget.original, kind: _kind) &&
        mounted) {
      widget.onSaved();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final locked = c.busy ||
        c.reviewRequired ||
        !c.canEdit ||
        widget.original?.canEdit == false;
    return LayoutBuilder(
        builder: (context, limits) => Form(
            key: _form,
            child: Column(children: [
              Expanded(
                  child: ListView(padding: const EdgeInsets.all(20), children: [
                TextButton.icon(
                    key: const Key('control-close'),
                    onPressed: c.busy ? null : widget.onClose,
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Volver a controles')),
                Text(
                    widget.original == null
                        ? 'Nuevo control'
                        : 'Editar control',
                    style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 12),
                const Text(
                    'Registra únicamente información necesaria para el cuidado. La fecha corresponde al día del control, sin conversión de zona horaria.'),
                const SizedBox(height: 16),
                if (c.data?.clinicalLog == true)
                  DropdownButtonFormField<String>(
                    key: const Key('control-kind'),
                    initialValue: _kind,
                    decoration:
                        const InputDecoration(labelText: 'Tipo de registro'),
                    items: [
                      for (final entry in controlKinds.entries)
                        DropdownMenuItem(
                            value: entry.key, child: Text(entry.value))
                    ],
                    onChanged: locked
                        ? null
                        : (value) {
                            if (value != null) {
                              setState(() => _kind = value);
                              widget.onDirty(true);
                            }
                          },
                  ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                    key: const Key('control-date'),
                    onPressed: locked ? null : _pick,
                    icon: const Icon(Icons.event_outlined),
                    label: Text(
                        'Fecha: ${MaterialLocalizations.of(context).formatCompactDate(_date)}')),
                const SizedBox(height: 16),
                TextFormField(
                    key: const Key('control-notes'),
                    controller: _notes,
                    readOnly: locked,
                    minLines: 3,
                    maxLines: 8,
                    maxLength: 1200,
                    textCapitalization: TextCapitalization.sentences,
                    decoration:
                        const InputDecoration(labelText: 'Notas del control'),
                    onChanged: (_) => widget.onDirty(true),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Escribe las notas del control.'
                        : v.trim().runes.length > 1200
                            ? 'Máximo 1200 caracteres.'
                            : null),
              ])),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: limits.maxHeight * .3),
                child: SingleChildScrollView(
                    primary: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (c.feedback != null)
                              Text(c.feedback!,
                                  key: const Key('control-feedback')),
                            if (c.error != null) ...[
                              Text(c.error!),
                              TextButton(
                                  onPressed: c.busy
                                      ? null
                                      : () => c.load(requestedPage: c.page),
                                  child: const Text(
                                      'Comprobar conexión y permisos'))
                            ],
                            if (c.reviewRequired)
                              const Text(
                                  'Conservamos tu texto. Vuelve al listado para revisar el resultado antes de continuar.'),
                            if (!c.busy && c.data != null && !c.data!.canEdit)
                              const Text(
                                  'Tu permiso cambió: ya no puedes modificar los controles.'),
                          ]),
                    )),
              ),
              SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                    child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          key: const Key('control-save'),
                          onPressed: locked ? null : _save,
                          child: Text(c.saving
                              ? 'Confirmando guardado…'
                              : 'Guardar control'),
                        )),
                  )),
            ])));
  }
}
