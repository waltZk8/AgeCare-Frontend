import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../photos/photos_panel.dart';
import '../../medications/medications_panel.dart';
import '../../vitals/vitals_panel.dart';
import 'controls_panel.dart';

class HealthPanel extends StatefulWidget {
  final String patientId;
  final int initialSection;
  final bool showDoseList;
  final bool medicationReminders;
  final VoidCallback onAccessLost;
  final ValueChanged<bool> onDraftChanged;
  const HealthPanel(
      {super.key,
      required this.patientId,
      this.initialSection = 0,
      this.showDoseList = false,
      this.medicationReminders = false,
      required this.onAccessLost,
      required this.onDraftChanged});
  @override
  State<HealthPanel> createState() => _HealthState();
}

class _HealthState extends State<HealthPanel> {
  late int section = widget.initialSection;
  bool dirty = false;
  Future<void> select(int next) async {
    if (next == section) return;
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
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final (index, key, label, icon) in const [
                (0, 'health-controls', 'Controles', Icons.assignment_outlined),
                (1, 'health-photos', 'Fotografías', Icons.photo_outlined),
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
                  avatar: Icon(icon, size: 18),
                  label: Text(label),
                  selected: section == index,
                  selectedColor: SectionTone.health.tint(context),
                  onSelected: (_) => select(index),
                ),
            ],
          ),
        ),
        Expanded(
            child: section == 3
                ? VitalsPanel(
                    patientId: widget.patientId,
                    onAccessLost: widget.onAccessLost,
                    onDraftChanged: (v) {
                      dirty = v;
                      widget.onDraftChanged(v);
                    })
                : section == 2
                    ? MedicationsPanel(
                        patientId: widget.patientId,
                        openDoses: widget.showDoseList,
                        medicationReminders: widget.medicationReminders,
                        onAccessLost: widget.onAccessLost,
                        onDraftChanged: (v) {
                          dirty = v;
                          widget.onDraftChanged(v);
                        })
                    : section == 1
                        ? PhotosPanel(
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
      ]));
}
