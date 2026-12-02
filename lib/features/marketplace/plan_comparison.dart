import 'package:flutter/material.dart';

/// Funcionalidades 8.7. No prices, checkout or activation action.
class PlanComparison extends StatelessWidget {
  const PlanComparison({super.key});
  static const rows = <({String label, bool free})>[
    (label: 'Check-in y tareas del día', free: true),
    (
      label:
          'Registro de información: medicamentos, observaciones, signos vitales e incidentes',
      free: true
    ),
    (label: 'Alarma de medicamentos', free: true),
    (label: 'Chat de texto y voz con la familia', free: true),
    (label: 'Emergencia / SOS', free: true),
    (label: 'Enviar fotos al grupo familiar', free: false),
    (label: 'Ofertas de trabajo', free: false),
    (label: 'Perfil profesional destacado', free: false),
    (label: 'Historial y reportes extendidos', free: false),
  ];
  @override
  Widget build(BuildContext context) => Card(
      child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Compara gratis y premium',
                style: Theme.of(context).textTheme.titleLarge),
            const Text(
                'El cuidado diario sigue siendo gratuito. Premium amplía comunicación, oportunidades y reportes. Sin cobros ni precios en la app.'),
            for (final row in rows)
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(row.label,
                            style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 4),
                        Wrap(spacing: 16, runSpacing: 4, children: [
                          Text(
                              'Gratis: ${row.free ? 'Incluido' : 'No incluido'}'),
                          const Text('Premium: Incluido')
                        ]),
                        const Divider()
                      ])),
          ])));
}
