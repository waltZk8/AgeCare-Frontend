import 'package:flutter/material.dart';
import '../../photos/photos_panel.dart';
import '../../medications/medications_panel.dart';
import '../../vitals/vitals_panel.dart';
import 'controls_panel.dart';

class HealthPanel extends StatefulWidget {
  final String patientId;
  final VoidCallback onAccessLost;
  final ValueChanged<bool> onDraftChanged;
  const HealthPanel(
      {super.key,
      required this.patientId,
      required this.onAccessLost,
      required this.onDraftChanged});
  @override
  State<HealthPanel> createState() => _HealthState();
}

class _HealthState extends State<HealthPanel> {
  int section = 0;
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
  Widget build(BuildContext context) => Column(children: [
        Wrap(spacing: 12, children: [
          ChoiceChip(
              key: const Key('health-controls'),
              label: const Text('Controles'),
              selected: section == 0,
              onSelected: (_) => select(0)),
          ChoiceChip(
              key: const Key('health-photos'),
              label: const Text('Fotografías'),
              selected: section == 1,
              onSelected: (_) => select(1)),
          ChoiceChip(
              key: const Key('health-medications'),
              label: const Text('Medicamentos'),
              selected: section == 2,
              onSelected: (_) => select(2)),
          ChoiceChip(
              key: const Key('health-vitals'),
              label: const Text('Monitoreo'),
              selected: section == 3,
              onSelected: (_) => select(3))
        ]),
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
      ]);
}
