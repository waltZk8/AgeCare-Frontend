import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/domain/enums.dart';
import '../../../core/theme/app_colors.dart';
import '../../photos/photos_panel.dart';
import '../../medications/medications_panel.dart';
import '../../vitals/vitals_panel.dart';
import 'controls_panel.dart';

class HealthPanel extends StatefulWidget {
  final RoleType? role;
  final String patientId;
  final int initialSection;
  final bool showDoseList;
  final void Function(int section, bool doses)? onNavigate;
  final bool? medicationReminders;
  final VoidCallback onAccessLost;
  final ValueChanged<bool> onDraftChanged;
  const HealthPanel(
      {super.key,
      required this.patientId,
      this.role,
      this.initialSection = 0,
      this.showDoseList = false,
      this.onNavigate,
      this.medicationReminders = false,
      required this.onAccessLost,
      required this.onDraftChanged});
  @override
  State<HealthPanel> createState() => _HealthState();
}

class _HealthState extends State<HealthPanel> {
  late int section = widget.initialSection;
  bool dirty = false;
  final _tabs = ScrollController();

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> select(int next) async {
    if (next == section) return;
    if (widget.onNavigate != null) {
      widget.onNavigate!(next, false);
      return;
    }
    if (dirty) {
      final leave = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                  title: const Text('Hay cambios sin guardar'),
                  content: const Text(
                      'Al cambiar de sección se descartará el borrador. Un envío sin confirmar puede haberse guardado.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Seguir aquí')),
                    TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Cambiar sección'))
                  ]));
      if (!mounted || leave != true) return;
    }
    widget.onDraftChanged(false);
    setState(() {
      dirty = false;
      section = next;
    });
  }

  @override
  Widget build(BuildContext context) => Material(
      color: SectionTone.health.background(context),
      child: LayoutBuilder(builder: (context, constraints) {
        final compact = constraints.maxWidth < 480;
        void documents() =>
            context.push('/patients/${widget.patientId}/documents');
        final largeTabs = MediaQuery.textScalerOf(context).scale(14) >= 21;
        final shortLandscape = constraints.maxWidth > constraints.maxHeight &&
            (constraints.maxHeight < 260 ||
                largeTabs && constraints.maxHeight < 420);
        final actions = <Widget>[
          for (final (index, key, label, icon) in const [
            (0, 'health-controls', 'Controles', Icons.assignment_outlined),
            (1, 'health-photos', 'Fotografías clínicas', Icons.photo_outlined),
            (
              2,
              'health-medications',
              'Medicamentos',
              Icons.medication_outlined
            ),
            (3, 'health-vitals', 'Monitoreo', Icons.monitor_heart_outlined),
          ])
            ChoiceChip(
              key: Key(key),
              avatar: compact ? null : Icon(icon, size: 18),
              materialTapTargetSize: MaterialTapTargetSize.padded,
              label: Text(label),
              selected: section == index,
              selectedColor: SectionTone.health.strongTint(context),
              onSelected: (_) => select(index),
            ),
          if (widget.role != null && widget.role != RoleType.elder)
            PopupMenuButton<String>(
              key: const Key('health-care-actions'),
              tooltip: 'Alertas, incidentes y relevo',
              onSelected: (view) =>
                  context.push('/patients/${widget.patientId}/$view'),
              itemBuilder: (_) => const [
                PopupMenuItem(
                    value: 'dose-alerts', child: Text('Alertas de cuidado')),
                PopupMenuItem(
                    value: 'care-notes', child: Text('Incidentes y relevo')),
              ],
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Chip(
                    label: const Text('Alertas y relevo'),
                    avatar: compact
                        ? null
                        : const Icon(Icons.more_horiz, size: 18)),
              ),
            ),
          if (widget.role != null && widget.role != RoleType.elder)
            ActionChip(
              key: const Key('health-documents'),
              materialTapTargetSize: MaterialTapTargetSize.padded,
              avatar: const Icon(Icons.description_outlined, size: 18),
              label: const Text('Documentos'),
              onPressed: () async {
                if (dirty) {
                  final proceed = await showDialog<bool>(
                      context: context,
                      builder: (dialog) => AlertDialog(
                            title: const Text('Hay cambios sin guardar'),
                            content: const Text(
                                'Guarda tus cambios antes de abrir Documentos.'),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(dialog, false),
                                  child: const Text('Volver'))
                            ],
                          ));
                  if (proceed != true) return;
                }
                if (context.mounted) documents();
              },
            ),
        ];
        return Column(children: [
          Padding(
            padding: shortLandscape
                ? const EdgeInsets.fromLTRB(12, 4, 12, 4)
                : const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: shortLandscape
                ? Scrollbar(
                    controller: _tabs,
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      key: PageStorageKey('health-tabs-${widget.patientId}'),
                      controller: _tabs,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(children: [
                        for (final action in actions)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: action,
                          ),
                      ]),
                    ),
                  )
                : Wrap(spacing: 8, runSpacing: 3, children: actions),
          ),
          Expanded(
              child: section == 3
                  ? VitalsPanel(
                      key: ValueKey(widget.patientId),
                      patientId: widget.patientId,
                      isElder: widget.role == RoleType.elder,
                      onAccessLost: widget.onAccessLost,
                      onDraftChanged: (v) {
                        dirty = v;
                        widget.onDraftChanged(v);
                      })
                  : section == 2
                      ? MedicationsPanel(
                          patientId: widget.patientId,
                          openDoses: widget.showDoseList,
                          onDosesChanged: widget.onNavigate == null
                              ? null
                              : (v) => widget.onNavigate!(2, v),
                          medicationReminders: widget.medicationReminders,
                          onAccessLost: widget.onAccessLost,
                          onDraftChanged: (v) {
                            dirty = v;
                            widget.onDraftChanged(v);
                          })
                      : section == 1
                          ? PhotosPanel(
                              category: 'clinical',
                              onOpenDocuments: widget.role != RoleType.elder
                                  ? documents
                                  : null,
                              patientId: widget.patientId,
                              onAccessLost: widget.onAccessLost,
                              onDraftChanged: (v) {
                                dirty = v;
                                widget.onDraftChanged(v);
                              })
                          : ControlsPanel(
                              patientId: widget.patientId,
                              onAccessLost: widget.onAccessLost,
                              onDraftChanged: (v) {
                                dirty = v;
                                widget.onDraftChanged(v);
                              }))
        ]);
      }));
}
