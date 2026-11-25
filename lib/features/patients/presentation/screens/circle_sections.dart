import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';

class CaregiverRegister extends StatelessWidget {
  final VoidCallback onMedication;
  final VoidCallback onControls;
  final VoidCallback onPhoto;
  final ValueChanged<String> onMessage;

  const CaregiverRegister({
    super.key,
    required this.onMedication,
    required this.onControls,
    required this.onPhoto,
    required this.onMessage,
  });

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Registrar',
                  style: Theme.of(context).textTheme.headlineMedium),
              const Text(
                  'Comparte novedades con el círculo o registra cuidados.'),
              const SizedBox(height: 14),
              Card(
                color: SectionTone.health.tint(context),
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.medication_outlined),
                      title: const Text('Confirmar medicamento'),
                      subtitle: const Text(
                          'Revisa las tomas del día y registra su estado.'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: onMedication,
                    ),
                    ListTile(
                      leading: const Icon(Icons.edit_note),
                      title: const Text('Nueva observación'),
                      subtitle: const Text(
                          'Prepara un mensaje para el chat del círculo.'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => onMessage('Observación: '),
                    ),
                    ListTile(
                      leading: const Icon(Icons.monitor_heart_outlined),
                      title: const Text('Controles de salud'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: onControls,
                    ),
                    ListTile(
                      leading: const Icon(Icons.photo_camera_outlined),
                      title: const Text('Compartir foto'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: onPhoto,
                    ),
                    ListTile(
                      leading: const Icon(Icons.report_outlined),
                      title: const Text('Informar un incidente'),
                      subtitle: const Text(
                          'Prepara un mensaje. Para urgencias, usa los canales de emergencia.'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => onMessage('Incidente: '),
                    ),
                    ListTile(
                      leading: const Icon(Icons.swap_horiz),
                      title: const Text('Nota de relevo'),
                      subtitle: const Text(
                          'Comparte la nota en el chat del círculo.'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => onMessage('Nota de relevo: '),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}

class ElderEntertainment extends StatefulWidget {
  const ElderEntertainment({super.key});

  @override
  State<ElderEntertainment> createState() => _ElderEntertainmentState();
}

class _ElderEntertainmentState extends State<ElderEntertainment> {
  static const _jokes = [
    '¿Qué le dijo una taza a otra? ¿Qué taza-ciendo?',
    '¿Cómo se despiden los químicos? Ácido un placer.',
    '¿Qué le dijo un semáforo a otro? ¡No me mires, que me estoy cambiando!',
  ];
  static const _riddles = [
    ('Cuanto más me quitas, más grande soy. ¿Qué soy?', 'Un agujero.'),
    ('Tengo agujas y no sé coser. ¿Qué soy?', 'Un reloj.'),
    ('Puedo llenar una habitación sin ocupar espacio. ¿Qué soy?', 'La luz.'),
  ];
  bool _riddle = false;
  bool _revealed = false;
  int _index = 0;
  bool _memory = false;
  List<int> _cards = [0, 0, 1, 1, 2, 2]..shuffle();
  final _matched = <int>{};
  final _turned = <int>[];

  static const _symbols = [('🌷', 'Flor'), ('☀️', 'Sol'), ('🦋', 'Mariposa')];

  void _turnCard(int index) {
    if (_turned.length == 2 ||
        _turned.contains(index) ||
        _matched.contains(index)) {
      return;
    }
    setState(() {
      _turned.add(index);
      if (_turned.length == 2 && _cards[_turned.first] == _cards[index]) {
        _matched.addAll(_turned);
        _turned.clear();
      }
    });
  }

  Widget _memoryGame(BuildContext context) => Card(
        color: Theme.of(context).colorScheme.tertiaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Encuentra las parejas',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Semantics(
                liveRegion: true,
                child: Text(_matched.length == _cards.length
                    ? '¡Encontraste todas las parejas!'
                    : '${_matched.length ~/ 2} de 3 parejas'),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var index = 0; index < _cards.length; index++)
                    SizedBox(
                      width: 76,
                      height: 64,
                      child: OutlinedButton(
                        style:
                            OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                        onPressed:
                            _matched.contains(index) || _turned.length == 2
                                ? null
                                : () => _turnCard(index),
                        child:
                            _turned.contains(index) || _matched.contains(index)
                                ? Semantics(
                                    label: _symbols[_cards[index]].$2,
                                    excludeSemantics: true,
                                    child: Text(_symbols[_cards[index]].$1),
                                  )
                                : Text('Carta ${index + 1}',
                                    textAlign: TextAlign.center),
                      ),
                    ),
                ],
              ),
              if (_turned.length == 2)
                TextButton(
                  onPressed: () => setState(_turned.clear),
                  child: const Text('Volver a tapar las cartas'),
                ),
              TextButton(
                onPressed: () => setState(() {
                  _cards = [0, 0, 1, 1, 2, 2]..shuffle();
                  _matched.clear();
                  _turned.clear();
                }),
                child: const Text('Nueva partida'),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Text('Entretenimiento', style: theme.textTheme.headlineMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              children: [
                for (final (label, riddle) in const [
                  ('Chistes', false),
                  ('Adivinanzas', true)
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: !_memory && _riddle == riddle,
                    onSelected: (selected) {
                      if (!selected) return;
                      setState(() {
                        _riddle = riddle;
                        _memory = false;
                        _index = 0;
                        _revealed = false;
                      });
                    },
                  ),
                ChoiceChip(
                  label: const Text('Memoria'),
                  selected: _memory,
                  onSelected: (selected) {
                    if (selected) setState(() => _memory = true);
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_memory)
              _memoryGame(context)
            else ...[
              Card(
                color: theme.colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_riddle ? _riddles[_index].$1 : _jokes[_index],
                          style: theme.textTheme.headlineSmall),
                      if (_riddle && _revealed) ...[
                        const SizedBox(height: 14),
                        Semantics(
                            liveRegion: true, child: Text(_riddles[_index].$2)),
                      ],
                    ],
                  ),
                ),
              ),
              if (_riddle && !_revealed)
                TextButton(
                  onPressed: () => setState(() => _revealed = true),
                  child: const Text('Ver respuesta'),
                ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => setState(() {
                  _index = (_index + 1) %
                      (_riddle ? _riddles.length : _jokes.length);
                  _revealed = false;
                }),
                icon: const Icon(Icons.arrow_forward),
                label: Text(_riddle ? 'Otra adivinanza' : 'Otro chiste'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
