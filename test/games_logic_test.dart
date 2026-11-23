import 'dart:math';

import 'package:agecare_app/features/entertainment/entertainment_progress.dart';
import 'package:agecare_app/features/entertainment/game_models.dart';
import 'package:agecare_app/features/entertainment/jokes_bank.dart';
import 'package:agecare_app/features/entertainment/riddle_bank.dart';
import 'package:flutter_test/flutter_test.dart';

class _Storage implements EntertainmentStorage {
  final data = <String, String>{};

  @override
  Future<String?> read(String account) async => data[account];

  @override
  Future<void> write(String account, String value) async =>
      data[account] = value;
}

void main() {
  test('banco de chistes íntegro y sin frases duplicadas', () {
    expect(jokes.length, greaterThanOrEqualTo(80));
    expect(jokes.map((joke) => joke.id).toSet(), hasLength(jokes.length));
    expect(jokes.map((joke) => joke.category).toSet().length,
        greaterThanOrEqualTo(7));
    final lines = <String>{};
    for (final joke in jokes) {
      expect(joke.category.trim(), isNotEmpty);
      for (final line in [joke.setup, joke.punchline]) {
        expect(line.trim(), isNotEmpty);
        expect(line.length, inInclusiveRange(15, 200));
        expect(lines.add(line.trim().toLowerCase()), isTrue);
      }
    }
  });

  test(
      'adivinanzas originales con tres alternativas distintas y respuesta válida',
      () {
    expect(riddles.length, greaterThanOrEqualTo(30));
    expect(riddles.map((riddle) => riddle.question).toSet(),
        hasLength(riddles.length));
    for (final riddle in riddles) {
      expect(riddle.question.length, inInclusiveRange(15, 200));
      expect(riddle.options.toSet(), hasLength(3));
      expect(
          riddle.options.every((answer) => answer.trim().isNotEmpty), isTrue);
      expect(riddle.answer, inInclusiveRange(0, 2));
    }
  });

  test('fecha consistente durante el día y cambia al día siguiente', () {
    final a = dailyIndex(DateTime(2026, 11, 22, 0), jokes.length);
    final b = dailyIndex(DateTime(2026, 11, 22, 23, 59), jokes.length);
    final c = dailyIndex(DateTime(2026, 11, 23), jokes.length);
    expect(a, b);
    expect(c, (a + 1) % jokes.length);
  });

  test(
      'la bolsa agota el banco, se restaura y evita repetir al cambiar de ciclo',
      () {
    final ids = jokes.map((joke) => joke.id).toList();
    final bag = JokeBag(ids, Random(5))..markSeen(ids.first);
    final firstCycle = <String>[
      ids.first,
      for (var n = 0; n < 30; n++) bag.draw()
    ];
    final restored =
        JokeBag(ids, Random(6), remaining: bag.remaining, last: bag.last);
    while (restored.remaining.isNotEmpty) {
      firstCycle.add(restored.draw());
    }
    expect(firstCycle.toSet(), unorderedEquals(ids));
    expect(firstCycle, hasLength(ids.length));
    expect(restored.draw(), isNot(firstCycle.last));
  });

  test(
      'almacena bolsa, reacciones y estrellas solo para la cuenta correspondiente',
      () async {
    final store = _Storage();
    final date = DateTime(2026, 11, 22);
    final first = EntertainmentProgress(store, 'qa-a', random: Random(3));
    await first.markDaily(date);
    final joke = (await first.anotherJoke())!;
    expect(joke.id, isNot(first.dailyJoke(date).id));
    await first.react(joke, JokeReaction.laugh);
    await first.recordWin(Activity.memory, 0);
    await first.recordWin(Activity.memory, 0);
    first.dispose();

    final next = EntertainmentProgress(store, 'qa-a', random: Random(7));
    final different = EntertainmentProgress(store, 'qa-b', random: Random(7));
    await next.ready;
    await different.ready;
    expect(next.reactionTo(joke), JokeReaction.laugh);
    expect(next.stars, 2);
    expect(next.winsAt(Activity.memory, 0), 2);
    expect((await next.anotherJoke())?.id, isNot(joke.id));
    expect(different.stars, 0);
    expect(different.reactionTo(joke), isNull);
    next.dispose();
    different.dispose();
  });

  for (final pairs in [3, 6, 8]) {
    test('memoria reparte dos cartas por cada una de $pairs parejas', () {
      for (var seed = 0; seed < 20; seed++) {
        final deck = memoryDeck(pairs, Random(seed));
        expect(deck, hasLength(pairs * 2));
        expect(deck.toSet(), hasLength(pairs));
        for (final value in deck.toSet()) {
          expect(deck.where((card) => card == value), hasLength(2));
        }
      }
    });
  }

  for (final size in puzzleSizes) {
    test(
        'rompecabezas ${size.rows} × ${size.cols} siempre admite solución por intercambios',
        () {
      final count = size.rows * size.cols;
      final order = List.generate(count, (index) => index);
      for (var seed = 0; seed < 30; seed++) {
        final puzzle = SwapPuzzle(count, Random(seed));
        expect(puzzle.solved, isFalse);
        expect(puzzle.order, unorderedEquals(order));
        for (var index = 0; index < count; index++) {
          puzzle.swap(index, puzzle.order.indexOf(index));
        }
        expect(puzzle.solved, isTrue);
        expect(puzzle.order, order);
      }
    });
  }

  for (final size in [6, 8]) {
    test(
        'sopa $size × $size tiene palabras completas dentro del tablero y sin choques',
        () {
      for (final theme in wordThemes) {
        final words = theme.words.take(size == 6 ? 4 : 6).toList();
        for (var seed = 0; seed < 20; seed++) {
          final grid = WordGrid.generate(size, words, Random(seed));
          expect(grid.letters, hasLength(size));
          expect(
              grid.letters.every((row) =>
                  row.length == size &&
                  row.every((letter) => letter.length == 1)),
              isTrue);
          expect(grid.positions.keys, unorderedEquals(words));
          final used = <Cell>{};
          for (final entry in grid.positions.entries) {
            final path = entry.value;
            expect(path, wordLine(path.first, path.last));
            expect(path, hasLength(entry.key.length));
            for (final (index, cell) in path.indexed) {
              expect(cell.row, inInclusiveRange(0, size - 1));
              expect(cell.col, inInclusiveRange(0, size - 1));
              expect(used.add(cell), isTrue);
              expect(grid.letters[cell.row][cell.col], entry.key[index]);
            }
          }
        }
      }
    });
  }

  test('la sopa admite ambos sentidos y rechaza líneas quebradas', () {
    const a = (row: 2, col: 2);
    const b = (row: 4, col: 4);
    expect(wordLine(a, b)!.reversed, wordLine(b, a));
    expect(wordLine(a, (row: 3, col: 4)), isNull);
  });
}
