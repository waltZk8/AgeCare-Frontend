import 'package:flutter/material.dart';
import 'assistant_screen.dart';

void _openAssistant(BuildContext context, AssistantScreen screen) =>
    showDialog<void>(
        context: context,
        builder: (_) => Dialog(
            insetPadding: const EdgeInsets.all(12),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(width: 480, height: 610, child: screen)));

class AskVitalsSummaryButton extends StatelessWidget {
  const AskVitalsSummaryButton({super.key, required this.patientId});

  final String patientId;

  @override
  Widget build(BuildContext context) => Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
          onPressed: () => _openAssistant(
              context,
              AssistantScreen(
                  patientId: patientId,
                  inSheet: true,
                  initialQuestion: 'Resumen de signos de hoy')),
          icon: const Icon(Icons.auto_awesome_outlined),
          label: const Text('Pedir resumen de signos')));
}

/// Abre el asistente sobre un registro concreto. El servidor vuelve a
/// comprobar que sea de este círculo y visible para el perfil.
class AskAboutButton extends StatelessWidget {
  final String patientId, kind, label;
  final Object? id;
  const AskAboutButton(
      {super.key,
      required this.patientId,
      required this.kind,
      required this.id,
      required this.label});

  @override
  Widget build(BuildContext context) {
    final record = id?.toString();
    if (record == null || record.isEmpty) return const SizedBox.shrink();
    return Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
            key: Key('ask-about-$record'),
            onPressed: () => _openAssistant(
                context,
                AssistantScreen(
                    patientId: patientId,
                    inSheet: true,
                    about:
                        AssistantTopic(kind: kind, id: record, label: label))),
            icon: const Icon(Icons.auto_awesome_outlined),
            label: const Text('Preguntar sobre esto')));
  }
}
