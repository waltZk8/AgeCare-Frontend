part of 'entertainment.dart';

class _DotsGame extends ConsumerStatefulWidget {
  const _DotsGame();
  @override
  ConsumerState<_DotsGame> createState() => _DotsGameState();
}

class _DotsGameState extends ConsumerState<_DotsGame> {
  int figure = 0;
  int next = 0;
  String? feedback;

  @override
  Widget build(BuildContext context) =>
      _LeisureViewport(builder: (context, width) {
        final drawing = _dotFigures[figure];
        final won = next == drawing.points.length;
        final dimension = min(500.0, max(320.0, width));
        final size = Size.square(dimension);
        final path = _DotPath(drawing.points, next, won,
            Theme.of(context).colorScheme.onSecondaryContainer);
        return [
          const _LeisureHeading('Conecta los puntos'),
          Text(
              '${drawing.name} · Figura ${figure + 1} de ${_dotFigures.length}'),
          const Text('Toca los números en orden.'),
          _RoundFeedback(
            Activity.dots,
            won
                ? '¡Figura completa!'
                : feedback ?? 'Busca el número ${next + 1}.',
            won: won,
            suggestion: figure < _dotFigures.length - 1
                ? 'Prueba la siguiente figura: tiene más puntos.'
                : null,
          ),
          Center(
              child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox.fromSize(
              size: size,
              child: DecoratedBox(
                decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(24)),
                child: Stack(children: [
                  Positioned.fill(
                      child: IgnorePointer(child: CustomPaint(painter: path))),
                  for (var index = 0; index < drawing.points.length; index++)
                    Positioned(
                      left: path.position(index, size).dx - 32,
                      top: path.position(index, size).dy - 32,
                      child: SizedBox.square(
                        dimension: 64,
                        child: _LeisureButton(
                          '${index + 1}',
                          index < next
                              ? null
                              : () {
                                  if (index != next) {
                                    setState(() => feedback =
                                        'Vamos con calma. Busca el ${next + 1}.');
                                    return;
                                  }
                                  setState(() {
                                    next++;
                                    feedback = null;
                                  });
                                  if (next == drawing.points.length) {
                                    _win(ref, Activity.dots);
                                  }
                                },
                          compact: true,
                          selected: index < next,
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          )),
          _controls([
            _LeisureButton(
                'Otra figura',
                () => setState(() {
                      figure = (figure + 1) % _dotFigures.length;
                      next = 0;
                      feedback = null;
                    })),
            _LeisureButton(
                'Empezar de nuevo',
                () => setState(() {
                      next = 0;
                      feedback = null;
                    })),
          ]),
        ];
      });
}

class _PuzzleGame extends ConsumerStatefulWidget {
  const _PuzzleGame();
  @override
  ConsumerState<_PuzzleGame> createState() => _PuzzleGameState();
}

class _PuzzleGameState extends ConsumerState<_PuzzleGame> {
  final random = Random();
  int level = 0;
  int scene = 0;
  int? selected;
  bool guide = false;
  late SwapPuzzle puzzle = SwapPuzzle(9, random);

  void _mix() {
    final size = puzzleSizes[level];
    puzzle = SwapPuzzle(size.rows * size.cols, random);
    selected = null;
    guide = false;
  }

  void _choose(int index) {
    if (puzzle.solved) return;
    final first = selected;
    if (first == null || first == index) {
      setState(() => selected = first == index ? null : index);
      return;
    }
    setState(() {
      puzzle.swap(first, index);
      selected = null;
    });
    if (puzzle.solved) _win(ref, Activity.puzzle, level);
  }

  @override
  Widget build(BuildContext context) =>
      _LeisureViewport(builder: (context, width) {
        final size = puzzleSizes[level];
        final boardWidth = min(568.0, max(256.0, width));
        return [
          const _LeisureHeading('Rompecabezas'),
          Text(_puzzleScenes[scene]),
          const Text(
              'Toca dos piezas para intercambiarlas. Los números indican su lugar en la ilustración.'),
          _controls([
            for (final (index, layout) in puzzleSizes.indexed)
              _LeisureButton(
                  '${layout.rows} × ${layout.cols}',
                  () => setState(() {
                        level = index;
                        _mix();
                      }),
                  selected: level == index),
            _LeisureButton(
                guide ? 'Volver a las piezas' : 'Ver paisaje de ayuda',
                () => setState(() => guide = !guide)),
          ]),
          _RoundFeedback(
            Activity.puzzle,
            puzzle.solved
                ? '¡Paisaje completo!'
                : selected == null
                    ? 'Elige una pieza.'
                    : 'Toca otra pieza para intercambiarlas.',
            won: puzzle.solved,
            level: level,
            suggestion: level < puzzleSizes.length - 1
                ? 'Ya armaste dos en este nivel. ¿Probamos el siguiente?'
                : null,
          ),
          Center(
              child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: boardWidth,
              height: boardWidth * size.rows / size.cols,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: guide
                    ? Semantics(
                        label:
                            'Ilustración completa de ${_puzzleScenes[scene]}',
                        image: true,
                        child: CustomPaint(
                            painter: _Landscape(scene, size.rows, size.cols,
                                dark: Theme.of(context).brightness ==
                                    Brightness.dark)))
                    : GridView.count(
                        crossAxisCount: size.cols,
                        primary: false,
                        physics: const NeverScrollableScrollPhysics(),
                        padding: EdgeInsets.zero,
                        children: [
                          for (final (index, piece) in puzzle.order.indexed)
                            Semantics(
                              selected: selected == index,
                              label:
                                  'Pieza ${piece + 1}, posición ${index + 1}',
                              child: Material(
                                child: InkWell(
                                  onTap: puzzle.solved
                                      ? null
                                      : () => _choose(index),
                                  splashFactory:
                                      MediaQuery.disableAnimationsOf(context)
                                          ? NoSplash.splashFactory
                                          : null,
                                  child: Stack(fit: StackFit.expand, children: [
                                    CustomPaint(
                                        painter: _Landscape(
                                            scene, size.rows, size.cols,
                                            piece: piece,
                                            dark:
                                                Theme.of(context).brightness ==
                                                    Brightness.dark)),
                                    IgnorePointer(
                                        child: DecoratedBox(
                                      decoration: BoxDecoration(
                                          border: Border.all(
                                        color: selected == index
                                            ? Theme.of(context)
                                                .colorScheme
                                                .primary
                                            : Theme.of(context)
                                                .colorScheme
                                                .outline,
                                        width: selected == index ? 4 : 1,
                                      )),
                                    )),
                                    Align(
                                      alignment: Alignment.center,
                                      child: ExcludeSemantics(
                                          child: DecoratedBox(
                                        decoration: BoxDecoration(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .surface,
                                            borderRadius:
                                                BorderRadius.circular(20)),
                                        child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7),
                                            child: Text('${piece + 1}',
                                                style: _leisureText(context,
                                                    weight: FontWeight.w700))),
                                      )),
                                    ),
                                  ]),
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
            ),
          )),
          _controls([
            _LeisureButton('Mezclar', () => setState(_mix)),
            _LeisureButton(
                'Otro paisaje',
                () => setState(() {
                      scene = (scene + 1) % _puzzleScenes.length;
                      _mix();
                    })),
          ]),
        ];
      });
}

const _memoryThemes = [
  (
    name: 'Frutas',
    cards: [
      ('🍓', 'Frutilla'),
      ('🍐', 'Pera'),
      ('🍌', 'Plátano'),
      ('🍇', 'Uvas'),
      ('🍊', 'Naranja'),
      ('🍉', 'Sandía'),
      ('🍍', 'Piña'),
      ('🥝', 'Kiwi')
    ]
  ),
  (
    name: 'Animales',
    cards: [
      ('🐶', 'Perro'),
      ('🐱', 'Gato'),
      ('🐸', 'Rana'),
      ('🐦', 'Pájaro'),
      ('🐰', 'Conejo'),
      ('🐢', 'Tortuga'),
      ('🦋', 'Mariposa'),
      ('🐝', 'Abeja')
    ]
  ),
  (
    name: 'En casa',
    cards: [
      ('☕', 'Taza'),
      ('🪑', 'Silla'),
      ('🧹', 'Escoba'),
      ('🧺', 'Canasto'),
      ('🛏️', 'Cama'),
      ('🕰️', 'Reloj'),
      ('💡', 'Bombilla'),
      ('🥄', 'Cuchara')
    ]
  ),
];

class _MemoryGame extends ConsumerStatefulWidget {
  const _MemoryGame();
  @override
  ConsumerState<_MemoryGame> createState() => _MemoryGameState();
}

class _MemoryGameState extends ConsumerState<_MemoryGame> {
  static const pairCounts = [3, 6, 8];
  final random = Random();
  final matched = <int>{};
  final turned = <int>[];
  int level = 0;
  int theme = 0;
  late List<int> deck = memoryDeck(pairCounts[level], random);

  void _deal() {
    deck = memoryDeck(pairCounts[level], random);
    matched.clear();
    turned.clear();
  }

  void _turn(int index) {
    if (turned.length == 2 ||
        turned.contains(index) ||
        matched.contains(index)) {
      return;
    }
    setState(() {
      turned.add(index);
      if (turned.length == 2 && deck[turned.first] == deck[index]) {
        matched.addAll(turned);
        turned.clear();
      }
    });
    if (matched.length == deck.length) _win(ref, Activity.memory, level);
  }

  @override
  Widget build(BuildContext context) =>
      _LeisureViewport(builder: (context, width) {
        final won = matched.length == deck.length;
        final columns = width >= 540 ? 4 : 3;
        final boardWidth = min(width, 580.0);
        final cardWidth = (boardWidth - (columns - 1) * 8) / columns;
        return [
          const _LeisureHeading('Memoria de parejas'),
          const Text('Da vuelta dos cartas y busca dibujos iguales.'),
          _controls([
            for (final (index, count) in pairCounts.indexed)
              _LeisureButton(
                  '$count parejas',
                  () => setState(() {
                        level = index;
                        _deal();
                      }),
                  selected: level == index),
          ]),
          _controls([
            for (final (index, group) in _memoryThemes.indexed)
              _LeisureButton(
                  group.name,
                  () => setState(() {
                        theme = index;
                        _deal();
                      }),
                  selected: theme == index),
          ]),
          _RoundFeedback(
            Activity.memory,
            won
                ? '¡Encontraste todas las parejas!'
                : turned.length == 2
                    ? '¡Casi! Probemos otra vez.'
                    : '${matched.length ~/ 2} de ${pairCounts[level]} parejas',
            level: level,
            won: won,
            suggestion: level < pairCounts.length - 1
                ? 'Ya encontraste todas dos veces. ¿Probamos más parejas?'
                : null,
          ),
          Center(
            child: SizedBox(
                width: boardWidth,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (index, face) in deck.indexed)
                      SizedBox(
                        width: cardWidth,
                        child: _LeisureButton(
                          turned.contains(index) || matched.contains(index)
                              ? _memoryThemes[theme].cards[face].$1
                              : '${index + 1}',
                          () => _turn(index),
                          key: ValueKey('memory-card-$index'),
                          compact: true,
                          selected:
                              turned.contains(index) || matched.contains(index),
                          semantics: matched.contains(index)
                              ? 'Pareja encontrada: ${_memoryThemes[theme].cards[face].$2}'
                              : turned.contains(index)
                                  ? _memoryThemes[theme].cards[face].$2
                                  : 'Carta ${index + 1} boca abajo',
                        ),
                      ),
                  ],
                )),
          ),
          _controls([
            if (turned.length == 2)
              _LeisureButton(
                  'Volver a tapar las cartas', () => setState(turned.clear),
                  primary: true),
            _LeisureButton('Nueva partida', () => setState(_deal)),
          ]),
        ];
      });
}

class _DifferencesGame extends ConsumerStatefulWidget {
  const _DifferencesGame();
  @override
  ConsumerState<_DifferencesGame> createState() => _DifferencesGameState();
}

class _DifferencesGameState extends ConsumerState<_DifferencesGame> {
  int scene = 0;
  String? feedback;
  int? hint;
  final found = <int>{};

  void _pick(int index, _Prop item) {
    if (found.length == 3 || found.contains(index)) return;
    setState(() {
      if (item.after == null) {
        feedback = '¡Casi! Ese lugar se ve igual. Probemos en otro.';
      } else {
        found.add(index);
        hint = null;
        feedback = null;
      }
    });
    if (found.length == 3) _win(ref, Activity.differences);
  }

  @override
  Widget build(BuildContext context) =>
      _LeisureViewport(builder: (context, width) {
        final picture = _scenes[scene];
        final won = found.length == 3;
        return [
          const _LeisureHeading('Encuentra las diferencias'),
          Text(picture.name),
          const Text(
              'Compara las escenas y toca los tres cambios de la segunda.'),
          _RoundFeedback(
              Activity.differences,
              won
                  ? '¡Encontraste las tres!'
                  : feedback ?? '${found.length} de 3 diferencias',
              won: won,
              suggestion: '¿Probamos con otra escena?'),
          Wrap(spacing: 12, runSpacing: 12, children: [
            for (final changed in [false, true])
              SizedBox(
                width: width >= 650 ? (width - 12) / 2 : width,
                child: _scenePanel(changed, picture.props),
              ),
          ]),
          _controls([
            _LeisureButton(
                'Dame una pista',
                won
                    ? null
                    : () => setState(() {
                          hint = picture.props.indexed
                              .firstWhere((item) =>
                                  item.$2.after != null &&
                                  !found.contains(item.$1))
                              .$1;
                          feedback =
                              'Pista: revisa ${picture.props[hint!].name.toLowerCase()}.';
                        })),
            _LeisureButton(
                'Otra escena',
                () => setState(() {
                      scene = (scene + 1) % _scenes.length;
                      found.clear();
                      feedback = null;
                      hint = null;
                    })),
          ]),
        ];
      });

  Widget _scenePanel(bool changed, List<_Prop> items) => DecoratedBox(
        decoration: BoxDecoration(
            color: changed
                ? Theme.of(context).colorScheme.secondaryContainer
                : Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(changed ? 'Segunda escena · toca aquí' : 'Primera escena'),
              const SizedBox(height: 8),
              for (var row = 0; row < 2; row++)
                Row(children: [
                  for (var col = 0; col < 3; col++)
                    Expanded(
                        child: Padding(
                      padding: const EdgeInsets.all(3),
                      child:
                          _spot(changed, row * 3 + col, items[row * 3 + col]),
                    )),
                ]),
            ],
          ),
        ),
      );

  Widget _spot(bool changed, int index, _Prop item) {
    final icon = changed ? item.after ?? item.before : item.before;
    final complete = changed && found.contains(index);
    if (changed) {
      return _LeisureButton(
        complete ? '✅' : icon,
        () => _pick(index, item),
        compact: true,
        selected: complete || hint == index,
        semantics: '${item.name}: $icon${complete ? ', encontrada' : ''}',
      );
    }
    return Semantics(
      label: '${item.name}: $icon',
      excludeSemantics: true,
      child: Center(
          child: SizedBox(
              height: 64,
              child: Center(
                child: Text(icon,
                    style: _leisureText(context), textAlign: TextAlign.center),
              ))),
    );
  }
}
