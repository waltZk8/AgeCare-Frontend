import 'package:flutter/material.dart';
import 'assistant_screen.dart';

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
            onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => Dialog(
                    insetPadding: const EdgeInsets.all(12),
                    clipBehavior: Clip.antiAlias,
                    child: SizedBox(
                        width: 480,
                        height: 610,
                        child: AssistantScreen(
                            patientId: patientId,
                            inSheet: true,
                            about: AssistantTopic(
                                kind: kind, id: record, label: label))))),
            icon: const Icon(Icons.auto_awesome_outlined),
            label: const Text('Preguntar sobre esto')));
  }
}
