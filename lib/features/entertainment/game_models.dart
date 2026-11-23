import 'dart:math';

enum Activity {
  dots('Conecta los puntos', 'Toca los números en orden y descubre la figura.',
      '🔢', 1),
  puzzle('Rompecabezas', 'Intercambia piezas para reconstruir una ilustración.',
      '🧩', 2),
  differences('Encuentra las diferencias',
      'Compara dos escenas y descubre qué cambió.', '🌻', 2),
  memory('Memoria de parejas', 'Da vuelta dos cartas y encuentra sus parejas.',
      '🎴', 2),
  riddles('Adivinanzas', 'Escoge entre tres respuestas y descubre la solución.',
      '💡', 1),
  words('Sopa de letras sencilla', 'Busca palabras y toca sus dos extremos.',
      '🔎', 3);

  const Activity(this.title, this.description, this.emoji, this.difficulty);
  final String title, description, emoji;
  final int difficulty;
}

int dailyIndex(DateTime date, int count) =>
    DateTime.utc(date.year, date.month, date.day)
        .difference(DateTime.utc(2026))
        .inDays %
    count;

List<int> memoryDeck(int pairs, Random random) => [
      for (var index = 0; index < pairs; index++) ...[index, index],
    ]..shuffle(random);

const puzzleSizes = [
  (rows: 3, cols: 3),
  (rows: 3, cols: 4),
  (rows: 4, cols: 4)
];

class SwapPuzzle {
  SwapPuzzle(int pieces, Random random)
      : order = List.generate(pieces, (index) => index)..shuffle(random) {
    if (solved) swap(0, order.length - 1);
  }

  final List<int> order;

  bool get solved => order.indexed.every((entry) => entry.$1 == entry.$2);

  void swap(int first, int second) {
    final piece = order[first];
    order[first] = order[second];
    order[second] = piece;
  }
}

typedef Cell = ({int row, int col});

List<Cell>? wordLine(Cell start, Cell end) {
  final rows = end.row - start.row;
  final cols = end.col - start.col;
  if (rows != 0 && cols != 0 && rows.abs() != cols.abs()) return null;
  return [
    for (var step = 0; step <= max(rows.abs(), cols.abs()); step++)
      (row: start.row + rows.sign * step, col: start.col + cols.sign * step),
  ];
}

const wordThemes = [
  (
    name: 'Frutas',
    words: ['PERA', 'UVA', 'MANGO', 'COCO', 'MANZANA', 'FRUTILLA']
  ),
  (
    name: 'Animales',
    words: ['PATO', 'LORO', 'GATO', 'PUMA', 'CONEJO', 'PINGUINO']
  ),
  (
    name: 'En casa',
    words: ['TAZA', 'MESA', 'VASO', 'SILLA', 'LAMPARA', 'CORTINA']
  ),
];

class WordGrid {
  const WordGrid(this.letters, this.positions);

  final List<List<String>> letters;
  final Map<String, List<Cell>> positions;

  factory WordGrid.generate(int size, List<String> words, Random random) {
    final directions = [
      (row: 0, col: 1),
      (row: 1, col: 0),
      if (size == 8) ...[
        (row: 1, col: 1),
        (row: -1, col: 1),
        (row: 0, col: -1),
        (row: -1, col: 0)
      ],
    ];
    final grid = List.generate(size, (_) => List.filled(size, ''));
    final positions = <String, List<Cell>>{};

    void place(String word, List<Cell> path) {
      positions[word] = path;
      for (final (index, cell) in path.indexed) {
        grid[cell.row][cell.col] = word[index];
      }
    }

    final sorted = [...words]..sort((a, b) => b.length.compareTo(a.length));
    for (final word in sorted) {
      final candidates = <List<Cell>>[];
      for (var row = 0; row < size; row++) {
        for (var col = 0; col < size; col++) {
          for (final direction in directions) {
            final path = [
              for (var i = 0; i < word.length; i++)
                (row: row + direction.row * i, col: col + direction.col * i),
            ];
            if (path.every((cell) =>
                cell.row >= 0 &&
                cell.row < size &&
                cell.col >= 0 &&
                cell.col < size &&
                grid[cell.row][cell.col].isEmpty)) {
              candidates.add(path);
            }
          }
        }
      }
      if (candidates.isEmpty) {
        // One word per row guarantees a solution for every supported theme.
        positions.clear();
        for (final row in grid) {
          row.fillRange(0, row.length, '');
        }
        final rows = List.generate(size, (index) => index)..shuffle(random);
        for (final (index, word) in sorted.indexed) {
          final offset = random.nextInt(size - word.length + 1);
          place(word, [
            for (var i = 0; i < word.length; i++)
              (row: rows[index], col: offset + i)
          ]);
        }
        break;
      }
      place(word, candidates[random.nextInt(candidates.length)]);
    }

    const alphabet = 'ABCDEFGHIJKLMNÑOPQRSTUVWXYZ';
    for (final row in grid) {
      for (var col = 0; col < row.length; col++) {
        if (row[col].isEmpty) {
          row[col] = alphabet[random.nextInt(alphabet.length)];
        }
      }
    }
    return WordGrid(grid, positions);
  }
}
