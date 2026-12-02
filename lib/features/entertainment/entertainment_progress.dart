import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/storage/device_storage.dart';

import '../auth/presentation/providers/session_provider.dart';
import 'game_models.dart';
import 'jokes_bank.dart';

abstract interface class EntertainmentStorage {
  Future<String?> read(String account);
  Future<void> write(String account, String data);
}

class _SecureEntertainmentStorage implements EntertainmentStorage {
  final _storage = deviceStorage;
  Future<void> _pending = Future.value();

  String _key(String account) =>
      'agecare_entertainment_v1_${Uri.encodeComponent(account)}';

  @override
  Future<String?> read(String account) async {
    await _pending;
    return _storage.read(key: _key(account));
  }

  @override
  Future<void> write(String account, String data) {
    final write =
        _pending.then((_) => _storage.write(key: _key(account), value: data));
    _pending = write.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return write;
  }
}

final entertainmentStorageProvider =
    Provider<EntertainmentStorage>((_) => _SecureEntertainmentStorage());

final entertainmentProgressProvider =
    ChangeNotifierProvider<EntertainmentProgress>((ref) {
  final account =
      ref.watch(sessionProvider.select((session) => session.valueOrNull?.id));
  return EntertainmentProgress(
      ref.watch(entertainmentStorageProvider), account);
});

class JokeBag {
  JokeBag(this._ids, this._random, {List<String>? remaining, String? last})
      : last = _ids.contains(last) ? last : null,
        _remaining = remaining == null
            ? (List.of(_ids)..shuffle(_random))
            : remaining.where(_ids.contains).toSet().toList();

  final List<String> _ids;
  final Random _random;
  final List<String> _remaining;
  String? last;

  List<String> get remaining => List.unmodifiable(_remaining);

  void markSeen(String id) {
    _remaining.remove(id);
    last = id;
  }

  String draw() {
    if (_remaining.isEmpty) {
      _remaining.addAll(_ids);
      _remaining.shuffle(_random);
      if (_remaining.length > 1 && _remaining.last == last) {
        final previous = _remaining.removeLast();
        _remaining.insert(0, previous);
      }
    }
    return last = _remaining.removeLast();
  }
}

enum JokeReaction { laugh, okay }

class EntertainmentProgress extends ChangeNotifier {
  EntertainmentProgress(this._storage, this._account, {Random? random})
      : _random = random ?? Random() {
    _bag = JokeBag(_ids, _random);
    ready = _load();
  }

  static final _ids = jokes.map((joke) => joke.id).toList(growable: false);
  static final _jokesById = {for (final joke in jokes) joke.id: joke};
  final EntertainmentStorage _storage;
  final String? _account;
  final Random _random;
  late JokeBag _bag;
  final _categoryBags = <String, JokeBag>{};
  late final Future<void> ready;
  final _reactions = <String, JokeReaction>{};
  final _wins = <String, int>{};
  String? _dailyDate;
  bool _disposed = false;
  bool loading = true;
  bool storageFailed = false;

  int get stars => _wins.values.fold(0, (total, wins) => total + wins);
  JokeReaction? reactionTo(Joke joke) => _reactions[joke.id];
  int winsAt(Activity activity, int level) =>
      _wins['${activity.name}:$level'] ?? 0;

  Joke dailyJoke(DateTime date) => jokes[dailyIndex(date, jokes.length)];

  Future<void> _load() async {
    try {
      final account = _account;
      final raw = account == null ? null : await _storage.read(account);
      if (raw == null) return;
      final data = jsonDecode(raw);
      if (data is! Map) return;
      final remaining = data['remaining'];
      final last = data['last'];
      _bag = JokeBag(_ids, _random,
          remaining:
              remaining is List ? remaining.whereType<String>().toList() : null,
          last: last is String ? last : null);
      final date = data['daily'];
      _dailyDate =
          data['jokes_catalog'] == jokesCatalogVersion && date is String
              ? date
              : null;
      final wins = data['wins'];
      if (wins is Map) {
        for (final entry in wins.entries) {
          final key = entry.key;
          final value = entry.value;
          if (key is String && value is int && value > 0) _wins[key] = value;
        }
      }
      final reactions = data['reactions'];
      if (reactions is Map) {
        for (final entry in reactions.entries) {
          final key = entry.key;
          if (key is! String || !_jokesById.containsKey(key)) continue;
          for (final reaction in JokeReaction.values) {
            if (reaction.name == entry.value) _reactions[key] = reaction;
          }
        }
      }
    } catch (_) {
      storageFailed = true;
    } finally {
      loading = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> markDaily(DateTime date) async {
    await ready;
    if (_disposed) return;
    final key = '${date.year}-${date.month}-${date.day}';
    if (_dailyDate == key) return;
    _dailyDate = key;
    _bag.markSeen(dailyJoke(date).id);
    _changed();
  }

  Future<Joke?> anotherJoke({String? category}) async {
    await ready;
    if (_disposed) return null;
    final Joke joke;
    if (category == null) {
      joke = _jokesById[_bag.draw()]!;
    } else {
      final ids = jokes
          .where((joke) => joke.category == category)
          .map((joke) => joke.id)
          .toList(growable: false);
      if (ids.isEmpty) return null;
      final bag = _categoryBags.putIfAbsent(category, () {
        final next = JokeBag(ids, _random);
        final last = _bag.last;
        if (last != null && ids.contains(last)) next.markSeen(last);
        return next;
      });
      joke = _jokesById[bag.draw()]!;
      _bag.markSeen(joke.id);
    }
    _changed();
    return joke;
  }

  Future<void> react(Joke joke, JokeReaction reaction) async {
    await ready;
    if (_disposed) return;
    _reactions[joke.id] = reaction;
    _changed();
  }

  Future<void> recordWin(Activity activity, int level) async {
    await ready;
    if (_disposed) return;
    final key = '${activity.name}:$level';
    _wins[key] = winsAt(activity, level) + 1;
    _changed();
  }

  void _changed() {
    notifyListeners();
    final account = _account;
    if (account == null) return;
    final snapshot = jsonEncode({
      'jokes_catalog': jokesCatalogVersion,
      'remaining': _bag.remaining,
      'last': _bag.last,
      'daily': _dailyDate,
      'wins': _wins,
      'reactions':
          _reactions.map((id, reaction) => MapEntry(id, reaction.name)),
    });
    unawaited(_persist(account, snapshot));
  }

  Future<void> _persist(String account, String snapshot) async {
    try {
      await _storage.write(account, snapshot);
    } catch (_) {
      storageFailed = true;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
