part of 'entertainment.dart';

const _spanishVoiceHelp =
    'La voz en español no está disponible. En los ajustes del dispositivo, busca «Voz» o «Texto a voz» e instala una voz en español. Puedes seguir leyendo aquí.';

mixin _NarratedScreen<T extends ConsumerStatefulWidget> on ConsumerState<T>
    implements WidgetsBindingObserver {
  late final JokeNarrator narrator;
  bool foreground = true;

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    final voice = narrator = ref.read(jokeNarratorProvider);
    voice.addListener(_voiceChanged);
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(
        sessionProvider.select((session) => session.valueOrNull?.id),
        (previous, next) {
      if (previous != next) {
        unawaited(narrator.stop());
        onSessionChanged();
      }
    });
    unawaited(voice.prepare());
  }

  void _voiceChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (!foreground) {
      unawaited(narrator.stop());
      onNarrationInterrupted();
    } else if (narrator.status != JokeVoiceStatus.ready) {
      unawaited(narrator.prepare());
    }
    if (mounted) setState(() {});
  }

  void onNarrationInterrupted() {}
  void onSessionChanged() => onNarrationInterrupted();

  Widget stopNarrationOnPop(Widget child) => PopScope<void>(
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) {
            onNarrationInterrupted();
            unawaited(narrator.stop());
          }
        },
        child: child,
      );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    narrator.removeListener(_voiceChanged);
    unawaited(narrator.stop());
    super.dispose();
  }
}

class _JokesPage extends ConsumerStatefulWidget {
  const _JokesPage();

  @override
  ConsumerState<_JokesPage> createState() => _JokesPageState();
}

class _JokesPageState extends ConsumerState<_JokesPage>
    with WidgetsBindingObserver, _NarratedScreen<_JokesPage> {
  final _today = DateTime.now();
  Joke? _other;
  String? _category;
  bool _revealed = false;
  bool _celebrate = false;
  bool _changing = false;
  int _story = 0;

  @override
  void initState() {
    super.initState();
    _markDaily();
  }

  void _markDaily() {
    unawaited(Future<void>.microtask(() async {
      if (mounted) {
        await ref.read(entertainmentProgressProvider).markDaily(_today);
      }
    }));
  }

  @override
  void onNarrationInterrupted() {
    _story++;
    _changing = false;
  }

  @override
  void onSessionChanged() {
    super.onSessionChanged();
    setState(() {
      _other = null;
      _category = null;
      _revealed = false;
      _celebrate = false;
    });
    _markDaily();
  }

  Future<void> _another() async {
    final progress = ref.read(entertainmentProgressProvider);
    final story = ++_story;
    setState(() => _changing = true);
    await narrator.stop();
    if (!mounted || story != _story) return;
    final next = await progress.anotherJoke(category: _category);
    if (!mounted || story != _story) return;
    setState(() {
      _changing = false;
      if (next != null) {
        _other = next;
        _revealed = false;
        _celebrate = false;
      }
    });
  }

  Future<void> _chooseCategory() async {
    final progress = ref.read(entertainmentProgressProvider);
    final story = ++_story;
    setState(() => _changing = true);
    await narrator.stop();
    if (!mounted || story != _story) return;
    final selected = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (context) => FractionallySizedBox(
            heightFactor: .85,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text('Elige una categoría',
                          style: _leisureText(context,
                              size: 24, weight: FontWeight.w800))),
                  Expanded(
                      child: ListView(
                          key: const Key('joke-category-options'),
                          padding: const EdgeInsets.all(12),
                          children: [
                        for (final category in [
                          'Todas las categorías',
                          ...jokeCategories
                        ])
                          Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _LeisureButton(category,
                                  () => Navigator.pop(context, category),
                                  key: Key('joke-category-$category'),
                                  selected: category ==
                                      (_category ?? 'Todas las categorías'))),
                      ])),
                  SafeArea(
                      top: false,
                      child: _LeisureButton(
                          'Cerrar categorías', () => Navigator.pop(context))),
                ])));
    if (!mounted || story != _story) return;
    if (selected == null) {
      setState(() => _changing = false);
      return;
    }
    final category = selected == 'Todas las categorías' ? null : selected;
    final next = await progress.anotherJoke(category: category);
    if (!mounted || story != _story) return;
    setState(() {
      _category = category;
      _other = next;
      _revealed = false;
      _celebrate = false;
      _changing = false;
    });
  }

  Future<void> _tell(Joke joke) async {
    final story = ++_story;
    setState(() {
      _revealed = false;
      _celebrate = false;
    });

    void reveal() {
      if (mounted && story == _story) setState(() => _revealed = true);
    }

    final voice = narrator.status == JokeVoiceStatus.ready;
    if (voice) {
      final success = await narrator.tell(joke, reveal: reveal);
      if (success && mounted && story == _story && foreground) {
        setState(() => _celebrate = true);
        try {
          await HapticFeedback.lightImpact();
        } on PlatformException {
          // The device may not support haptics.
        } on MissingPluginException {
          // Audio and the displayed joke already completed.
        }
      }
    } else {
      reveal();
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = ref.watch(entertainmentProgressProvider);
    final joke = _other ?? progress.dailyJoke(_today);
    final available = narrator.status == JokeVoiceStatus.ready;
    final canPlay = foreground && !narrator.playing && !_changing;

    return stopNarrationOnPop(
        _LeisureScaffold(child: _LeisureViewport(builder: (context, width) {
      final mascot =
          _JokeMascot(celebrate: _celebrate, speaking: narrator.playing);
      final bubble =
          _JokeBubble(joke: joke, daily: _other == null, revealed: _revealed);
      return [
        const _LeisureHeading('Chistes'),
        const SizedBox(height: 12),
        const ConsoleContentButton(kind: 'joke'),
        _controls([
          _LeisureButton(
              'Elegir categoría',
              _changing || progress.loading
                  ? null
                  : () => unawaited(_chooseCategory())),
        ]),
        Text(_category ?? 'Todas las categorías',
            key: const Key('joke-selected-category'),
            style: _leisureText(context, size: 24)),
        if (width >= 700)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 2, child: mascot),
              const SizedBox(width: 16),
              Expanded(flex: 5, child: bubble),
            ],
          )
        else ...[mascot, const SizedBox(height: 10), bubble],
        if (narrator.status == JokeVoiceStatus.unavailable) ...[
          const SizedBox(height: 12),
          const _LiveText(_spanishVoiceHelp),
        ],
        if (narrator.status == JokeVoiceStatus.checking) ...[
          const SizedBox(height: 12),
          const _LiveText('Buscando una voz en español…'),
        ],
        if (narrator.playing) ...[
          const SizedBox(height: 8),
          const _LiveText('Don Chispa está contando el chiste.'),
        ],
        _controls([
          _LeisureButton(
              'Cuéntame un chiste 🎤',
              canPlay
                  ? () => unawaited(
                      available ? _tell(joke) : showInstallVoice(context))
                  : null,
              primary: true),
          if (!available && !_revealed)
            _LeisureButton('Ver el remate',
                canPlay ? () => setState(() => _revealed = true) : null,
                primary: true),
          _LeisureButton(
              'Otro chiste',
              progress.loading || _changing
                  ? null
                  : () => unawaited(_another())),
          if (_revealed)
            _LeisureButton(
                'Repetir',
                canPlay
                    ? () {
                        if (available) {
                          unawaited(_tell(joke));
                        } else {
                          setState(() => _revealed = false);
                        }
                      }
                    : null),
        ]),
        if (_revealed)
          _controls([
            _LeisureButton('¡Me hizo reír! 😂',
                () => unawaited(progress.react(joke, JokeReaction.laugh)),
                selected: progress.reactionTo(joke) == JokeReaction.laugh),
            _LeisureButton('Más o menos 🙂',
                () => unawaited(progress.react(joke, JokeReaction.okay)),
                selected: progress.reactionTo(joke) == JokeReaction.okay),
          ]),
        if (progress.storageFailed)
          const _LiveText(
              'No pudimos guardar tus reacciones en este dispositivo.'),
      ];
    })));
  }
}

class _JokeMascot extends StatelessWidget {
  const _JokeMascot({required this.celebrate, required this.speaking});
  final bool celebrate, speaking;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);
    final expression = celebrate
        ? '😂'
        : speaking
            ? '🎙️'
            : '🧑‍🎤';
    return Column(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
              color: SectionTone.joy.tint(context), shape: BoxShape.circle),
          child: SizedBox.square(
            dimension: 106,
            child: Center(
              child: ExcludeSemantics(
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(expression),
                  duration: duration,
                  tween: Tween(begin: celebrate || speaking ? .85 : 1, end: 1),
                  builder: (context, scale, child) =>
                      Transform.scale(scale: scale, child: child),
                  child: Text(expression,
                      textScaler: TextScaler.noScaling,
                      style: _leisureText(context, size: 54)),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text('Don Chispa',
            textAlign: TextAlign.center,
            style: _leisureText(context, size: 24, weight: FontWeight.w800)),
      ],
    );
  }
}

class _JokeBubble extends StatelessWidget {
  const _JokeBubble(
      {required this.joke, required this.daily, required this.revealed});
  final Joke joke;
  final bool daily, revealed;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(daily ? 'Chiste del día' : joke.category,
                style:
                    _leisureText(context, size: 24, weight: FontWeight.w800)),
            const SizedBox(height: 12),
            Text(joke.setup),
            if (revealed) ...[
              const SizedBox(height: 16),
              if (joke.setup.startsWith('— '))
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('— '),
                  Expanded(child: _LiveText(joke.punchline)),
                ])
              else
                _LiveText(joke.punchline),
            ],
          ],
        ),
      ),
    );
  }
}
