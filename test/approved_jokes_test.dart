import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:agecare_app/features/entertainment/jokes_bank.dart';
import 'package:agecare_app/features/entertainment/joke_narrator.dart';
import 'package:agecare_app/features/entertainment/entertainment_progress.dart';
import 'package:agecare_app/features/entertainment/game_models.dart';
import 'package:flutter_test/flutter_test.dart';

const expectedCategories = {
  'Chistes cortos': 20,
  'El colmo': 14,
  'Preguntas con trampa': 18,
  'Jaimito y la escuela': 13,
  'En el restaurante': 12,
  'En la consulta': 10,
  'En casa': 13,
  'Adivinanzas fáciles': 10,
  'Adivinanzas medias': 9,
  'Para compartir': 5,
};
Map<int, (String, String)> approved() {
  final result = <int, (String, String)>{};
  var category = '';
  for (final line
      in File('test/fixtures/CHISTES_APROBADOS.md').readAsLinesSync()) {
    if (line.startsWith('## ')) {
      category = line.substring(3);
    }
    final match = RegExp(r'^(\d+)\. (.+)$').firstMatch(line);
    if (match != null) {
      result[int.parse(match[1]!)] = (
        switch (category) {
          'Adivinanzas de dificultad media' => 'Adivinanzas medias',
          'Adivinanzas para compartir' => 'Para compartir',
          _ => category
        },
        match[2]!
      );
    }
  }
  return result;
}

String approvedId(int n) => 'e20261201_${n.toString().padLeft(3, '0')}';

class LocalJokes implements EntertainmentStorage {
  final data = <String, String>{};
  @override
  Future<String?> read(String account) async => data[account];
  @override
  Future<void> write(String account, String value) async {
    data[account] = value;
  }
}

class RecordedVoice implements JokeVoice {
  final spoken = <(String, JokeDelivery)>[];
  @override
  Future<bool> prepare() async => true;
  @override
  Future<JokeSpeech> start(String text, JokeDelivery delivery) async {
    spoken.add((text, delivery));
    return JokeSpeech(Future.value(true));
  }

  @override
  Future<void> finish({required bool interrupt}) async {}
}

void main() {
  test('E cada categoría agota su contenido sin repetir ni mezclar tipos',
      () async {
    final progress =
        EntertainmentProgress(LocalJokes(), null, random: Random(7));
    addTearDown(progress.dispose);
    for (final category in expectedCategories.entries) {
      final drawn = <String>[];
      for (var n = 0; n < category.value; n++) {
        final joke = (await progress.anotherJoke(category: category.key))!;
        expect(joke.category, category.key);
        drawn.add(joke.id);
      }
      expect(drawn.toSet(), hasLength(category.value));
      final following = (await progress.anotherJoke(category: category.key))!;
      expect(following.id, isNot(drawn.last));
    }
    expect(await progress.anotherJoke(category: 'Retirada'), isNull);
    expect(await progress.anotherJoke(), isNotNull);
  });
  test('E fuente aprobada intacta y cantidades exactas por categoría', () {
    final fixture = File('test/fixtures/CHISTES_APROBADOS.md');
    final source = File('../../contexto/CHISTES_APROBADOS.md');
    if (source.existsSync()) {
      expect(fixture.readAsBytesSync(), source.readAsBytesSync());
    }
    final rows = approved();
    expect(rows, hasLength(124));
    expect(jokes, hasLength(124));
    expect({
      for (final category in expectedCategories.keys)
        category: jokes.where((j) => j.category == category).length
    }, expectedCategories);
    expect(
        jokes.map((j) => j.category).toSet(), expectedCategories.keys.toSet());
  });
  test(
      'E cada texto coincide literalmente y los identificadores no se reutilizan',
      () {
    final ids = jokes.map((j) => j.id).toSet();
    expect(ids, hasLength(124));
    for (var n = 1; n <= 120; n++) {
      expect(ids, isNot(contains('j${n.toString().padLeft(2, '0')}')));
    }
    for (final entry in approved().entries) {
      final id = approvedId(entry.key);
      expect(ids, contains(id), reason: 'Texto ${entry.key}');
      final joke = jokes.singleWhere((j) => j.id == id);
      expect(joke.category, entry.value.$1);
      expect('${joke.setup} — ${joke.punchline}', entry.value.$2,
          reason: 'Texto ${entry.key}');
    }
  });
  test('E diálogos conservan todos los turnos y ocultan solo el último', () {
    for (final entry
        in approved().entries.where((e) => e.value.$2.startsWith('— '))) {
      final row = entry.value.$2;
      final split = row.lastIndexOf(' — ');
      final joke = jokes.firstWhere((j) => j.id == approvedId(entry.key),
          orElse: () => jokes.first);
      expect(joke.setup, row.substring(0, split),
          reason: 'Diálogo ${entry.key}');
      expect(joke.punchline, row.substring(split + 3));
    }
  });
  test(
      'E favoritos retirados no se reasignan y se conservan juegos y otras cuentas',
      () async {
    final store = LocalJokes();
    store.data['other'] = 'Preferencia ajena intacta';
    store.data['qa'] = jsonEncode({
      'last': 'j01',
      'remaining': [
        for (var n = 1; n <= 120; n++) 'j${n.toString().padLeft(2, '0')}'
      ],
      'reactions': {
        for (var n = 1; n <= 120; n++)
          'j${n.toString().padLeft(2, '0')}': 'laugh'
      },
      'daily': '2026-12-1',
      'wins': {'memory:0': 3, 'puzzle:1': 2}
    });
    final progress = EntertainmentProgress(store, 'qa', random: Random(1));
    addTearDown(progress.dispose);
    await progress.ready;
    expect(progress.stars, 5);
    expect(progress.winsAt(Activity.memory, 0), 3);
    expect(jokes.every((j) => progress.reactionTo(j) == null), isTrue);
    final next = await progress.anotherJoke();
    expect(next!.id, startsWith('e20261201_'));
    await progress.react(next, JokeReaction.laugh);
    await Future<void>.delayed(Duration.zero);
    final restored = EntertainmentProgress(store, 'qa');
    addTearDown(restored.dispose);
    await restored.ready;
    expect(restored.reactionTo(next), JokeReaction.laugh);
    expect(restored.stars, 5);
    expect(store.data['other'], 'Preferencia ajena intacta');
  });
  test('E voz conserva diálogos aprobados, orden, pausa y remate', () async {
    for (final n in [1, 59, 61, 80, 103, 105]) {
      final raw = approved()[n]!.$2;
      final split = raw.lastIndexOf(' — ');
      final voice = RecordedVoice();
      final pauses = <Duration>[];
      final narrator = JokeNarrator(voice, pause: (d) async {
        pauses.add(d);
      });
      await narrator.prepare();
      var reveal = false;
      final row = jokes.firstWhere((j) => j.id == approvedId(n),
          orElse: () => jokes.first);
      expect(await narrator.tell(row, reveal: () => reveal = true), isTrue);
      expect(voice.spoken, [
        (raw.substring(0, split), JokeDelivery.setup),
        (raw.substring(split + 3), JokeDelivery.punchline)
      ]);
      expect(pauses, [const Duration(milliseconds: 800)]);
      expect(reveal, isTrue);
      narrator.dispose();
    }
  });
}
