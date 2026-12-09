part of 'entertainment.dart';

class _RiddlesGame extends ConsumerStatefulWidget {
  const _RiddlesGame();
  @override
  ConsumerState<_RiddlesGame> createState() => _RiddlesGameState();
}

class _RiddlesGameState extends ConsumerState<_RiddlesGame>
    with WidgetsBindingObserver, _NarratedScreen<_RiddlesGame> {
  int index = 0;
  int? choice;
  bool solved = false;

  void _answer(int option, Riddle riddle) {
    if (solved) return;
    setState(() {
      choice = option;
      solved = option == riddle.answer;
    });
    if (solved) _win(ref, Activity.riddles);
  }

  @override
  Widget build(BuildContext context) =>
      stopNarrationOnPop(_LeisureViewport(builder: (context, width) {
        final riddle = riddles[index];
        return [
          const _LeisureHeading('Adivinanzas'),
          Text('Adivinanza ${index + 1} de ${riddles.length}'),
          const SizedBox(height: 12),
          DecoratedBox(
            decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant)),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(riddle.question,
                  style:
                      _leisureText(context, size: 24, weight: FontWeight.w700)),
            ),
          ),
          _controls([
            _LeisureButton(
                'Léemela',
                foreground && !narrator.playing
                    ? () => unawaited(narrator.status == JokeVoiceStatus.ready
                        ? narrator.readQuestion(riddle.question).then((_) {})
                        : showInstallVoice(context))
                    : null),
          ]),
          if (narrator.status == JokeVoiceStatus.unavailable)
            const Padding(
                padding: EdgeInsets.only(top: 8),
                child: _LiveText(_spanishVoiceHelp)),
          _RoundFeedback(
              Activity.riddles,
              solved
                  ? '¡Acertaste! ${riddle.options[riddle.answer]}.'
                  : choice == null
                      ? 'Escoge una opción.'
                      : '¡Casi! Probemos otra vez.',
              won: solved,
              suggestion: 'Ya resolviste dos. ¿Te animas con la siguiente?'),
          for (final (option, answer) in riddle.options.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _LeisureButton(
                  answer, solved ? null : () => _answer(option, riddle),
                  selected: solved && option == riddle.answer),
            ),
          _controls([
            _LeisureButton('Otra adivinanza', () {
              unawaited(narrator.stop());
              setState(() {
                index = (index + 1) % riddles.length;
                choice = null;
                solved = false;
              });
            }),
          ]),
        ];
      }));
}

class _WordGame extends ConsumerStatefulWidget {
  const _WordGame();
  @override
  ConsumerState<_WordGame> createState() => _WordGameState();
}

class _WordGameState extends ConsumerState<_WordGame> {
  final random = Random();
  final scroll = ScrollController();
  final found = <String>{};
  final marked = <Cell>{};
  int level = 0;
  int theme = 0;
  Cell? start;
  String? feedback;
  late WordGrid grid = _generate();

  int get size => level == 0 ? 6 : 8;

  WordGrid _generate() => WordGrid.generate(
        size,
        wordThemes[theme].words.take(level == 0 ? 4 : 6).toList(),
        random,
      );

  void _newBoard() {
    grid = _generate();
    start = null;
    feedback = null;
    found.clear();
    marked.clear();
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void _choose(Cell cell) {
    if (found.length == grid.positions.length) return;
    final first = start;
    if (first == null) {
      setState(() {
        start = cell;
        feedback = null;
      });
      return;
    }
    if (cell == first) {
      setState(() => start = null);
      return;
    }
    final path = wordLine(first, cell);
    final word = path
        ?.map((position) => grid.letters[position.row][position.col])
        .join();
    final reverse = word?.split('').reversed.join();
    setState(() {
      start = null;
      if (path != null && word != null && reverse != null) {
        final match = grid.positions.containsKey(word) ? word : reverse;
        if (grid.positions.containsKey(match)) {
          if (found.add(match)) {
            marked.addAll(path);
            feedback = '¡Encontraste $match!';
          } else {
            feedback = 'Ya encontraste $match. Busca otra palabra.';
          }
          return;
        }
      }
      feedback = '¡Casi! Probemos otra vez.';
    });
    if (found.length == grid.positions.length) _win(ref, Activity.words, level);
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _LeisureViewport(builder: (context, width) {
        final textSize = MediaQuery.textScalerOf(context).scale(20);
        final minimum = max(44.0, textSize + 4);
        final side = max(minimum, min(80.0, width / size));
        final needsScroll = side * size > width + .01;
        final won = found.length == grid.positions.length;
        return [
          const _LeisureHeading('Sopa de letras sencilla'),
          const Text(
              'Toca la primera y la última letra de una palabra. Puedes empezar por cualquiera de los dos extremos.'),
          _controls([
            _LeisureButton(
                '6 × 6',
                () => setState(() {
                      level = 0;
                      _newBoard();
                    }),
                selected: level == 0),
            _LeisureButton(
                '8 × 8',
                () => setState(() {
                      level = 1;
                      _newBoard();
                    }),
                selected: level == 1),
          ]),
          _controls([
            for (final (index, group) in wordThemes.indexed)
              _LeisureButton(
                  group.name,
                  () => setState(() {
                        theme = index;
                        _newBoard();
                      }),
                  selected: theme == index),
          ]),
          const Text('Palabras para buscar'),
          const SizedBox(height: 8),
          Wrap(spacing: 14, runSpacing: 4, children: [
            for (final word in grid.positions.keys)
              Text(found.contains(word) ? '✓ $word' : word,
                  semanticsLabel:
                      found.contains(word) ? '$word, encontrada' : word,
                  style: _leisureText(context, weight: FontWeight.w700)),
          ]),
          _RoundFeedback(
              Activity.words,
              won
                  ? '¡Encontraste todas las palabras!'
                  : feedback ??
                      (start == null
                          ? 'Elige una letra para empezar.'
                          : 'Ahora toca el otro extremo.'),
              level: level,
              won: won,
              suggestion: level == 0
                  ? 'Ya completaste dos sopas. ¿Probamos 8 × 8?'
                  : null),
          if (needsScroll)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                  'Mueve el tablero hacia los lados para ver todas las letras.'),
            ),
          Align(
            alignment: Alignment.topCenter,
            child: Scrollbar(
              controller: scroll,
              thumbVisibility: needsScroll,
              child: SingleChildScrollView(
                controller: scroll,
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.only(bottom: needsScroll ? 10 : 0),
                child: Column(
                  children: [
                    for (var row = 0; row < size; row++)
                      Row(children: [
                        for (var col = 0; col < size; col++)
                          SizedBox.square(
                            dimension: side,
                            child: _LeisureButton(
                              grid.letters[row][col],
                              () => _choose((row: row, col: col)),
                              compact: true,
                              selected: start == (row: row, col: col) ||
                                  marked.contains((row: row, col: col)),
                              semantics:
                                  '${grid.letters[row][col]}, fila ${row + 1}, columna ${col + 1}',
                            ),
                          ),
                      ]),
                  ],
                ),
              ),
            ),
          ),
          _controls([_LeisureButton('Nueva sopa', () => setState(_newBoard))]),
        ];
      });
}
