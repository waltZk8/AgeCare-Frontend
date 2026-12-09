import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/install_voice.dart';
import '../auth/presentation/providers/session_provider.dart';
import '../console/console_content.dart';
import 'news_feed.dart';
import 'news_speaker.dart';

export 'news_feed.dart';
export 'news_speaker.dart';

part 'news_view.dart';
part 'news_image.dart';

final _newsVoiceQueueProvider = Provider((_) => _NewsVoiceQueue());

class _NewsVoiceQueue {
  Future<void> _tail = Future.value();

  Future<void> run(Future<void> Function() command) {
    final pending = _tail.then((_) => command());
    _tail = pending.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return pending;
  }
}

class NewsScreen extends ConsumerStatefulWidget {
  const NewsScreen({super.key});

  @override
  ConsumerState<NewsScreen> createState() => _NewsScreenState();
}

class _NewsScreenState extends ConsumerState<NewsScreen>
    with WidgetsBindingObserver {
  late final NewsSpeaker _speaker;
  late final _NewsVoiceQueue _voiceQueue;
  late bool _foreground;
  bool _available = false;
  bool _busy = false;
  bool _continuous = false;
  bool _paused = false;
  int? _reading;
  int? _selected;
  String? _category;
  final _expanded = <int>{};
  int _generation = 0;
  int _utterance = 0;
  String? _voiceMessage;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    final lifecycle = binding.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _speaker = ref.read(newsSpeakerProvider);
    _voiceQueue = ref.read(_newsVoiceQueueProvider);
    unawaited(_voiceQueue.run(_initialize));
  }

  Future<void> _initialize() async {
    if (!mounted) return;
    var ready = false;
    try {
      ready = await _speaker.initialize();
    } catch (_) {
      // A missing native engine is also reported as an unavailable voice.
    }
    if (!mounted) return;
    setState(() {
      _available = ready;
      _voiceMessage = ready
          ? null
          : 'La voz en español no está disponible en este dispositivo.';
    });
  }

  bool _isCurrent(int generation) =>
      mounted && _foreground && generation == _generation;

  void _clearPlayback() {
    _utterance++;
    _reading = null;
    _paused = false;
    _continuous = false;
  }

  void _cancelVoice() {
    final shouldStop = _available || _reading != null || _busy;
    _generation++;
    _clearPlayback();
    _busy = false;
    if (_available) _voiceMessage = null;
    if (!shouldStop) return;
    final generation = _generation;
    unawaited(_voiceQueue.run(() async {
      try {
        await _speaker.stop();
      } catch (_) {
        if (mounted && generation == _generation) _showVoiceError();
      }
    }));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground) return;
    setState(() {
      _foreground = foreground;
      if (!foreground) _cancelVoice();
    });
    if (foreground && !_available) unawaited(_voiceQueue.run(_initialize));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelVoice();
    super.dispose();
  }

  void _showVoiceError() {
    setState(() {
      _clearPlayback();
      _available = false;
      _voiceMessage = 'No pudimos reproducir la voz en este dispositivo.';
    });
  }

  Future<void> _handleVoiceError(int generation) async {
    if (!_isCurrent(generation)) return;
    _showVoiceError();
    try {
      await _speaker.stop();
    } catch (_) {
      // The engine may have disconnected after accepting a command.
    }
  }

  void _command(Future<void> Function(int) action) {
    if (_busy || !_available || !_foreground) return;
    final generation = _generation;
    setState(() => _busy = true);
    unawaited(_voiceQueue.run(() async {
      if (!_isCurrent(generation)) return;
      try {
        if (_available) await action(generation);
      } catch (_) {
        await _handleVoiceError(generation);
      } finally {
        if (_isCurrent(generation)) setState(() => _busy = false);
      }
    }));
  }

  void _play(
    List<NewsItem> items,
    int index, {
    required bool continuous,
    int? from,
  }) {
    if (!_available) {
      unawaited(showInstallVoice(context));
      return;
    }
    _command((generation) async {
      if (from != null && _reading != from) return;
      _utterance++;
      if (_reading != null) await _speaker.stop();
      if (!_isCurrent(generation)) return;
      _continuous = continuous;
      await _speak(items, index, generation);
    });
  }

  Future<void> _speak(List<NewsItem> items, int index, int generation) async {
    final utterance = ++_utterance;
    setState(() {
      _reading = index;
      _selected = index;
      _paused = false;
      _voiceMessage = null;
    });
    await _speaker.speak(items[index].spokenText);

    final speaker = _speaker;
    if (speaker is! NewsSpeechCompletion) return;
    final result = (speaker as NewsSpeechCompletion).speechResult;
    if (result == null) return;
    unawaited(result.then((outcome) => _voiceQueue.run(() async {
          if (!_isCurrent(generation) || utterance != _utterance) return;
          try {
            if (outcome == NewsSpeechResult.failed) {
              await _handleVoiceError(generation);
            } else if (outcome == NewsSpeechResult.completed &&
                _continuous &&
                index + 1 < items.length) {
              await _speak(items, index + 1, generation);
            } else {
              setState(() {
                _clearPlayback();
                _voiceMessage = outcome == NewsSpeechResult.completed
                    ? 'Terminó la lectura.'
                    : 'Se interrumpió la lectura.';
              });
            }
          } catch (_) {
            await _handleVoiceError(generation);
          }
        })));
  }

  void _togglePause(List<NewsItem> items) {
    _command((generation) async {
      final index = _reading;
      if (index == null) return;
      if (_paused) {
        await _speak(items, index, generation);
      } else {
        _utterance++;
        await _speaker.pause();
        if (_isCurrent(generation)) setState(() => _paused = true);
      }
    });
  }

  void _step(List<NewsItem> items, int change) {
    final index = _reading;
    if (index == null) return;
    final next = index + change;
    if (next >= 0 && next < items.length) {
      _play(items, next, continuous: _continuous, from: index);
    }
  }

  Future<void> _open(NewsItem item) async {
    try {
      if (isNewsUrl(item.sourceUrl) &&
          await ref.read(newsUrlOpenerProvider).open(item.sourceUrl)) {
        return;
      }
    } catch (_) {
      // The external browser may be unavailable.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: _NewsColors.ink,
        content: Text(
          'No pudimos abrir la noticia. Inténtalo de nuevo.',
          style: _newsText(context, color: Colors.white),
        ),
      ),
    );
  }

  Future<void> _refresh() async {
    setState(_cancelVoice);
    ref.invalidate(newsFeedProvider);
    try {
      await ref.read(newsFeedProvider.future);
    } catch (_) {
      // The feed renders its own error state.
    }
  }

  void _resetSelection() {
    _selected = null;
    _expanded.clear();
  }

  void _select(int index, {required bool split}) {
    setState(() {
      _selected = index;
      if (!split && !_expanded.remove(index)) _expanded.add(index);
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(newsSpeakerProvider);
    ref.listen(sessionProvider, (_, __) {
      setState(() {
        _cancelVoice();
        _resetSelection();
        _category = null;
      });
    });
    ref.listen(newsFeedProvider, (previous, next) {
      if (previous?.hasValue != true) return;
      if (!next.isLoading &&
          identical(previous?.valueOrNull, next.valueOrNull)) {
        return;
      }
      setState(() {
        if (_reading != null || _busy) _cancelVoice();
        _resetSelection();
      });
    });
    final feed = ref.watch(newsFeedProvider);
    final items = feed.asData?.value ?? const <NewsItem>[];
    final reading = _reading;
    final readingLabel = _paused ? 'En pausa' : 'En lectura';
    final voiceEnabled = _foreground && !_busy;
    final canListenAll = !_available || _speaker is NewsSpeechCompletion;
    return ColoredBox(
      color: SectionTone.news.background(context),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1280),
          child: LayoutBuilder(builder: (context, limits) {
            final split = limits.maxWidth >= 840;
            final grid = limits.maxWidth >= 600 && !split;
            final labels =
                items.map((item) => _newsCategory(item.category).label).toSet();
            final otherCategories =
                labels.where((label) => label != 'Ciencia').toList()..sort();
            final categories = ['Ciencia', ...otherCategories];
            final indices = [
              for (var index = 0; index < items.length; index++)
                if (_category == null ||
                    _newsCategory(items[index].category).label == _category)
                  index,
            ];
            final selected = indices.contains(_selected)
                ? _selected
                : (split ? indices.firstOrNull : null);
            void refresh() => unawaited(_refresh());
            final header = _NewsHeader(
              wide: split,
              onRefresh: items.isEmpty ? null : refresh,
              onListenAll: canListenAll && items.isNotEmpty
                  ? () => _play(items, 0, continuous: true)
                  : null,
              voiceEnabled: voiceEnabled,
              voiceMessage: _voiceMessage,
              filters: items.isNotEmpty
                  ? _NewsFilters(
                      categories: categories,
                      selected: _category,
                      onSelected: (category) => setState(() {
                        _category = category;
                        _resetSelection();
                      }),
                    )
                  : null,
            );
            Widget card(int index) => _NewsCard(
                  key: ValueKey('news-card-$index'),
                  item: items[index],
                  featured: index == 0,
                  selected: selected == index,
                  expanded: _expanded.contains(index),
                  readingLabel: reading == index ? readingLabel : null,
                  onSelect: () => _select(index, split: false),
                  showVoice: true,
                  onListen: voiceEnabled
                      ? () => _play(items, index, continuous: false)
                      : null,
                  onOpen: () => unawaited(_open(items[index])),
                );

            return FocusTraversalGroup(
              child: Column(
                children: [
                  const ConsoleContentButton(kind: 'news'),
                  // The viewport ends above the player at its actual laid-out height.
                  Expanded(
                    child: feed.when(
                      skipLoadingOnRefresh: false,
                      skipLoadingOnReload: false,
                      loading: () => _NewsList(
                        header: header,
                        onRefresh: _refresh,
                        children: const [_NewsLoading()],
                      ),
                      error: (error, _) => _NewsList(
                        header: header,
                        onRefresh: _refresh,
                        children: [_NewsStatus.error(error, refresh)],
                      ),
                      data: (data) {
                        if (data.isEmpty) {
                          return _NewsList(
                            header: header,
                            onRefresh: _refresh,
                            children: [_NewsStatus.empty(refresh)],
                          );
                        }
                        if (indices.isEmpty) {
                          return _NewsList(
                            header: header,
                            onRefresh: _refresh,
                            children: [
                              Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Text(
                                      'No hay noticias de esta categoría entre las cargadas.'))
                            ],
                          );
                        }
                        if (!split) {
                          return _NewsList(
                            header: header,
                            onRefresh: _refresh,
                            grid: grid,
                            count: indices.length,
                            itemBuilder: (position) => card(indices[position]),
                          );
                        }
                        final index = selected ?? indices.first;
                        return _NewsSplit(
                          header: header,
                          onRefresh: _refresh,
                          count: indices.length,
                          entryBuilder: (position) {
                            final i = indices[position];
                            return _NewsIndexEntry(
                              key: ValueKey('news-card-$i'),
                              item: data[i],
                              featured: i == 0,
                              selected: i == index,
                              readingLabel: reading == i ? readingLabel : null,
                              onSelect: () => _select(i, split: true),
                            );
                          },
                          detail: _NewsDetail(
                            key: ValueKey('news-detail-$index'),
                            item: data[index],
                            featured: index == 0,
                            readingLabel:
                                reading == index ? readingLabel : null,
                            showVoice: true,
                            onListen: voiceEnabled
                                ? () => _play(data, index, continuous: false)
                                : null,
                            onOpen: () => unawaited(_open(data[index])),
                          ),
                        );
                      },
                    ),
                  ),
                  if (_available && reading != null && reading < items.length)
                    ConstrainedBox(
                      constraints:
                          BoxConstraints(maxHeight: limits.maxHeight * .48),
                      child: _NewsPlayer(
                        key: const ValueKey('news-player'),
                        wide: split,
                        title: items[reading].title,
                        paused: _paused,
                        onPrevious: voiceEnabled && reading > 0
                            ? () => _step(items, -1)
                            : null,
                        onToggle:
                            voiceEnabled ? () => _togglePause(items) : null,
                        onNext: voiceEnabled && reading + 1 < items.length
                            ? () => _step(items, 1)
                            : null,
                      ),
                    ),
                ],
              ),
            );
          }),
        ),
      ),
    );
  }
}
