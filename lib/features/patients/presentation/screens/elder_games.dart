import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'circle_sections.dart';

enum _Game {
  dots('Conecta los puntos', 'Dibuja figuras siguiendo los números', '🔢'),
  puzzle('Rompecabezas', 'Reconstruye paisajes pieza a pieza', '🧩'),
  differences('Encuentra las diferencias', 'Compara dos jardines', '🌻'),
  extras('Memoria y pasatiempos', 'Encuentra parejas, ríe y resuelve acertijos',
      '🎲');

  const _Game(this.title, this.description, this.emoji);
  final String title, description, emoji;
}

class ElderGames extends StatelessWidget {
  const ElderGames({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 920),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Juegos', style: theme.textTheme.headlineLarge),
            const SizedBox(height: 4),
            const Text('Elige una actividad y juega a tu ritmo.'),
            const SizedBox(height: 18),
            LayoutBuilder(builder: (context, limits) {
              final width = limits.maxWidth;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final game in _Game.values)
                    SizedBox(
                      width: width >= 640 ? (width - 12) / 2 : width,
                      child: Card(
                        color: game.index.isEven
                            ? theme.colorScheme.primaryContainer
                            : theme.colorScheme.tertiaryContainer,
                        margin: EdgeInsets.zero,
                        child: ListTile(
                          minTileHeight: 82,
                          leading: ExcludeSemantics(
                            child: Text(game.emoji,
                                textScaler: TextScaler.noScaling,
                                style: const TextStyle(fontSize: 25)),
                          ),
                          title: Text(game.title,
                              style: theme.textTheme.titleMedium),
                          subtitle: Text(game.description),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                                builder: (_) => _GamePage(game)),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }
}

class _GamePage extends StatefulWidget {
  const _GamePage(this.game);
  final _Game game;

  @override
  State<_GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<_GamePage> {
  static const _shapes = [
    (
      'Casa',
      [
        Offset(.22, .76),
        Offset(.22, .44),
        Offset(.50, .18),
        Offset(.78, .44),
        Offset(.78, .76)
      ]
    ),
    (
      'Barco',
      [
        Offset(.15, .58),
        Offset(.40, .58),
        Offset(.40, .15),
        Offset(.72, .43),
        Offset(.57, .48),
        Offset(.84, .65),
        Offset(.64, .85),
        Offset(.28, .85)
      ]
    ),
    (
      'Estrella',
      [
        Offset(.50, .12),
        Offset(.62, .36),
        Offset(.88, .38),
        Offset(.69, .56),
        Offset(.76, .85),
        Offset(.50, .71),
        Offset(.24, .85),
        Offset(.31, .56),
        Offset(.12, .38),
        Offset(.38, .36)
      ]
    ),
  ];
  static const _landscapes = [
    ('game-lake.jpg', 'Bonnie Moreland'),
    ('game-mountains.jpg', 'Karthika Manikandan'),
  ];
  static const _spots = [
    ('Sol', '☀️', '🌙', Offset(.80, .20)),
    ('Flor izquierda', '🌷', '🌻', Offset(.24, .76)),
    ('Mariposa', '🦋', '🐝', Offset(.58, .50)),
    ('Árbol', '🌳', '🌲', Offset(.22, .38)),
    ('Sendero', '🪨', '🍄', Offset(.53, .82)),
    ('Flor derecha', '🌼', '🌺', Offset(.81, .76)),
  ];
  static const _rounds = [
    {0, 1, 2},
    {3, 4, 5},
    {0, 1, 3}
  ];
  final _found = <int>{};
  int _round = 0, _shape = 0, _next = 0, _side = 2, _landscape = 0;
  List<int> _pieces = [2, 0, 3, 1];
  int? _selected;
  String? _feedback;
  bool _guide = false;

  String get _landscapePath => 'demo-web/assets/${_landscapes[_landscape].$1}';
  bool get _solved => _pieces.indexed.every((piece) => piece.$1 == piece.$2);

  void _mix() {
    _pieces = List.generate(_side * _side, (i) => i)..shuffle();
    if (_solved) {
      _pieces.add(_pieces.removeAt(0));
    }
    _selected = null;
    _guide = false;
  }

  void _swap(int index) {
    if (_solved) return;
    setState(() {
      final selected = _selected;
      if (selected == null) {
        _selected = index;
      } else {
        final piece = _pieces[selected];
        _pieces[selected] = _pieces[index];
        _pieces[index] = piece;
        _selected = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return Scaffold(
      appBar: AppBar(title: Text(widget.game.title)),
      body: SafeArea(
        child: widget.game == _Game.extras
            ? const ElderEntertainment()
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 840),
                  child: LayoutBuilder(builder: (context, limits) {
                    final board = math.min(
                        limits.maxWidth - 32, math.max(245.0, height * .65));
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      children: switch (widget.game) {
                        _Game.dots => _dots(board),
                        _Game.puzzle => _puzzle(board),
                        _Game.differences => _differences(),
                        _Game.extras => const [],
                      },
                    );
                  }),
                ),
              ),
      ),
    );
  }

  Widget _status(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Semantics(liveRegion: true, child: Text(text)),
      );

  List<Widget> _dots(double size) {
    final (name, points) = _shapes[_shape];
    final colors = Theme.of(context).colorScheme;
    return [
      Text('$name · Toca los números en orden.'),
      _status(_feedback ??
          (_next == points.length
              ? '¡Figura completa!'
              : 'Busca el número ${_next + 1}.')),
      Center(
        child: SizedBox.square(
          dimension: size,
          child: DecoratedBox(
            decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(24)),
            child: Stack(children: [
              Positioned.fill(
                  child: CustomPaint(
                      painter: _DotLine(
                points.take(_next).toList(),
                colors.primary,
                closed: _next == points.length,
              ))),
              for (final (index, point) in points.indexed)
                Positioned(
                  left: point.dx * size - 24,
                  top: point.dy * size - 24,
                  child: Semantics(
                    selected: index < _next,
                    child: SizedBox.square(
                      dimension: 48,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                            padding: EdgeInsets.zero,
                            shape: const CircleBorder()),
                        onPressed: index < _next
                            ? null
                            : () => setState(() {
                                  if (index == _next) {
                                    _next++;
                                    _feedback = null;
                                  } else {
                                    _feedback =
                                        'Vamos con calma. Busca el ${_next + 1}.';
                                  }
                                }),
                        child: Text('${index + 1}',
                            textScaler: TextScaler.noScaling),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 12),
      OutlinedButton(
          onPressed: () => setState(() {
                _shape = (_shape + 1) % _shapes.length;
                _next = 0;
                _feedback = null;
              }),
          child: const Text('Otra figura')),
    ];
  }

  List<Widget> _puzzle(double size) => [
        const Text('Toca dos piezas para intercambiarlas.'),
        _status(_solved
            ? '¡Paisaje completo!'
            : _selected == null
                ? 'Elige una pieza.'
                : 'Toca otra pieza para intercambiarlas.'),
        Wrap(spacing: 8, children: [
          for (final side in [2, 3])
            ChoiceChip(
                label: Text('$side × $side'),
                selected: side == _side,
                onSelected: (selected) {
                  if (selected) {
                    setState(() {
                      _side = side;
                      _mix();
                    });
                  }
                }),
          TextButton(
              onPressed: () => setState(() => _guide = !_guide),
              child: Text(
                  _guide ? 'Volver a las piezas' : 'Ver paisaje de ayuda')),
        ]),
        Center(
            child: SizedBox.square(
          dimension: size,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: _guide
                ? Image.asset(_landscapePath,
                    fit: BoxFit.cover, semanticLabel: 'Paisaje completo')
                : GridView.count(
                    padding: EdgeInsets.zero,
                    primary: false,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: _side,
                    children: [
                      for (final (index, piece) in _pieces.indexed)
                        Semantics(
                          label: 'Pieza ${piece + 1}, posición ${index + 1}',
                          selected: _selected == index,
                          button: true,
                          child: Material(
                            child: InkWell(
                              onTap: _solved ? null : () => _swap(index),
                              child: Stack(fit: StackFit.expand, children: [
                                ClipRect(
                                  child: OverflowBox(
                                    alignment: Alignment(
                                      2 * (piece % _side) / (_side - 1) - 1,
                                      2 * (piece ~/ _side) / (_side - 1) - 1,
                                    ),
                                    minWidth: size,
                                    maxWidth: size,
                                    minHeight: size,
                                    maxHeight: size,
                                    child: Image.asset(_landscapePath,
                                        fit: BoxFit.cover,
                                        excludeFromSemantics: true),
                                  ),
                                ),
                                IgnorePointer(
                                    child: DecoratedBox(
                                  decoration: BoxDecoration(
                                      border: Border.all(
                                    width: _selected == index ? 4 : 1,
                                    color: _selected == index
                                        ? Colors.amber
                                        : Colors.white70,
                                  )),
                                )),
                              ]),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        )),
        const SizedBox(height: 10),
        Wrap(spacing: 10, children: [
          TextButton(
              onPressed: () => setState(_mix), child: const Text('Mezclar')),
          TextButton(
              onPressed: () => setState(() {
                    _landscape = (_landscape + 1) % _landscapes.length;
                    _mix();
                  }),
              child: const Text('Otro paisaje')),
        ]),
        Text('Fotografía de ${_landscapes[_landscape].$2} · CC0'),
      ];

  List<Widget> _differences() => [
        const Text('Compara los jardines y toca los tres cambios del segundo.'),
        _status(_feedback ?? '${_found.length} de 3 diferencias'),
        LayoutBuilder(builder: (context, box) {
          final sideBySide = box.maxWidth >= 580;
          return Wrap(spacing: 12, runSpacing: 10, children: [
            for (final changed in [false, true])
              SizedBox(
                width: sideBySide ? (box.maxWidth - 12) / 2 : box.maxWidth,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(changed
                          ? 'Segundo jardín · toca aquí'
                          : 'Primer jardín'),
                      const SizedBox(height: 4),
                      SizedBox(
                        height: 175,
                        child: LayoutBuilder(
                            builder: (context, board) => DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Color(0xffcce8fa),
                                          Color(0xffdbeeca),
                                          Color(0xffa9d1a5),
                                        ]),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Stack(children: [
                                    for (final (i, (name, before, after, spot))
                                        in _spots.indexed)
                                      Positioned(
                                        left: spot.dx * board.maxWidth - 24,
                                        top: spot.dy * board.maxHeight - 24,
                                        child: Semantics(
                                          label: name,
                                          selected:
                                              changed && _found.contains(i),
                                          button: changed,
                                          child: SizedBox.square(
                                            dimension: 48,
                                            child: InkWell(
                                              borderRadius:
                                                  BorderRadius.circular(24),
                                              onTap: changed
                                                  ? () => setState(() {
                                                        if (_rounds[_round]
                                                            .contains(i)) {
                                                          _found.add(i);
                                                          _feedback = _found
                                                                      .length ==
                                                                  3
                                                              ? '¡Encontraste las tres!'
                                                              : null;
                                                        } else if (_found
                                                                .length <
                                                            3) {
                                                          _feedback =
                                                              'Ese lugar se ve igual. Prueba en otro.';
                                                        }
                                                      })
                                                  : null,
                                              child: Center(
                                                  child: ExcludeSemantics(
                                                child: Text(
                                                    changed &&
                                                            _found.contains(i)
                                                        ? '✅'
                                                        : changed &&
                                                                _rounds[_round]
                                                                    .contains(i)
                                                            ? after
                                                            : before,
                                                    textScaler:
                                                        TextScaler.noScaling,
                                                    style: const TextStyle(
                                                        fontSize: 30)),
                                              )),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ]),
                                )),
                      ),
                    ]),
              ),
          ]);
        }),
        const SizedBox(height: 8),
        Wrap(spacing: 10, children: [
          TextButton(
              onPressed: _found.length == 3
                  ? null
                  : () => setState(() {
                        final hint = _rounds[_round]
                            .firstWhere((i) => !_found.contains(i));
                        _feedback =
                            'Pista: revisa ${_spots[hint].$1.toLowerCase()}.';
                      }),
              child: const Text('Dame una pista')),
          TextButton(
              onPressed: () => setState(() {
                    _round = (_round + 1) % _rounds.length;
                    _found.clear();
                    _feedback = null;
                  }),
              child: const Text('Otro jardín')),
        ]),
      ];
}

class _DotLine extends CustomPainter {
  const _DotLine(this.points, this.color, {required this.closed});
  final List<Offset> points;
  final Color color;
  final bool closed;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final line = Path()
      ..moveTo(points.first.dx * size.width, points.first.dy * size.height);
    for (final point in points.skip(1)) {
      line.lineTo(point.dx * size.width, point.dy * size.height);
    }
    if (closed) line.close();
    canvas.drawPath(
        line,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(covariant _DotLine oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.color != color ||
      oldDelegate.closed != closed;
}
