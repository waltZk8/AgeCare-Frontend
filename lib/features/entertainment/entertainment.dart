import '../../core/utils/install_voice.dart';
import '../../core/theme/section_widgets.dart';
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../console/console_content.dart';
import '../auth/presentation/providers/session_provider.dart';
import 'entertainment_progress.dart';
import 'game_models.dart';
import 'joke_narrator.dart';
import 'jokes_bank.dart';
import 'riddle_bank.dart';

part 'board_games.dart';
part 'game_art.dart';
part 'word_games.dart';
part 'jokes_view.dart';

TextStyle _leisureText(BuildContext context,
        {double size = 20, FontWeight? weight, Color? color}) =>
    (Theme.of(context).textTheme.bodyLarge ?? const TextStyle()).copyWith(
      fontSize: size,
      fontWeight: weight,
      color: color ?? Theme.of(context).colorScheme.onSurface,
      height: 1.3,
    );

class EntertainmentHub extends ConsumerWidget {
  const EntertainmentHub({super.key});

  void _open(BuildContext context, Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(entertainmentProgressProvider);
    final daily =
        Activity.values[dailyIndex(DateTime.now(), Activity.values.length)];

    void openGame(Activity activity) => _open(context, _ActivityPage(activity));
    return _LeisureViewport(builder: (context, width) {
      final statusColor = SectionTone.readableOn(
        Theme.of(context).colorScheme.onSurface,
        SectionTone.joy.background(context),
      );
      final cards = [
        _ActivityCard(
          title: 'Chistes',
          description: 'Escucha o lee un chiste con Don Chispa.',
          emoji: '🎤',
          onTap: () => _open(context, const _JokesPage()),
        ),
        for (final activity in Activity.values)
          _ActivityCard(
            title: activity.title,
            description: activity.description,
            emoji: activity.emoji,
            difficulty: activity.difficulty,
            onTap: () => openGame(activity),
          ),
      ];
      return [
        const SectionHeading(
            title: 'Juegos',
            icon: Icons.sports_esports_outlined,
            tone: SectionTone.joy,
            compact: true),
        const Text('Elige una actividad y juega a tu ritmo.'),
        const SizedBox(height: 8),
        _LiveText(
          progress.loading
              ? 'Cargando estrellas…'
              : 'Estrellas: ${progress.stars} ⭐',
          color: statusColor,
        ),
        if (progress.storageFailed)
          Text('No pudimos guardar el progreso en este dispositivo.',
              style: TextStyle(color: statusColor)),
        const SizedBox(height: 16),
        _ActivityCard(
          title: 'Juego del día',
          description: '${daily.emoji} ${daily.title}',
          emoji: '⭐',
          difficulty: daily.difficulty,
          featured: true,
          onTap: () => openGame(daily),
        ),
        const SizedBox(height: 14),
        if (width >= 700)
          for (var i = 0; i < cards.length; i += 2) ...[
            if (i > 0) const SizedBox(height: 14),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: cards[i]),
                  const SizedBox(width: 14),
                  Expanded(
                      child: i + 1 < cards.length
                          ? cards[i + 1]
                          : const SizedBox.shrink()),
                ],
              ),
            ),
          ]
        else
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) const SizedBox(height: 14),
            cards[i],
          ],
      ];
    });
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({
    required this.title,
    required this.description,
    required this.emoji,
    required this.onTap,
    this.difficulty,
    this.featured = false,
  });

  final String title, description, emoji;
  final int? difficulty;
  final bool featured;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final strong = MediaQuery.highContrastOf(context);
    final fill =
        featured && !strong ? SectionTone.joy.tint(context) : colors.surface;
    final ink = SectionTone.readableOn(colors.onSurface, fill);
    final secondary = SectionTone.readableOn(colors.onSurfaceVariant, fill);
    return Semantics(
      key: ValueKey('activity-card-$title'),
      button: true,
      child: Material(
        color: fill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: strong ? colors.onSurface : colors.outlineVariant,
            width: strong ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          focusColor: SectionTone.joy.accent(context).withValues(alpha: .16),
          splashFactory: MediaQuery.disableAnimationsOf(context)
              ? NoSplash.splashFactory
              : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                      child: Text(emoji,
                          style: _leisureText(context, size: 24, color: ink))),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: _leisureText(context,
                              size: 24,
                              weight: FontWeight.w800,
                              color:
                                  SectionTone.joy.accent(context, on: fill))),
                      const SizedBox(height: 4),
                      Text(description,
                          style: _leisureText(context, color: secondary)),
                      if (difficulty case final stars?)
                        Semantics(
                          label: 'Dificultad $stars de 3',
                          excludeSemantics: true,
                          child: Text('★' * stars + '☆' * (3 - stars),
                              style: _leisureText(context,
                                  weight: FontWeight.w800, color: ink)),
                        ),
                    ],
                  )),
                  ExcludeSemantics(
                      child: Icon(Icons.chevron_right, color: ink)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActivityPage extends StatelessWidget {
  const _ActivityPage(this.activity);
  final Activity activity;

  @override
  Widget build(BuildContext context) => _LeisureScaffold(
        child: switch (activity) {
          Activity.dots => const _DotsGame(),
          Activity.puzzle => const _PuzzleGame(),
          Activity.differences => const _DifferencesGame(),
          Activity.memory => const _MemoryGame(),
          Activity.riddles => const _RiddlesGame(),
          Activity.words => const _WordGame(),
        },
      );
}

class _LeisureScaffold extends StatelessWidget {
  const _LeisureScaffold({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: SectionTone.joy.background(context),
        appBar: AppBar(
          backgroundColor: SectionTone.joy.background(context),
          leadingWidth: 64,
          leading: BackButton(
            color: SectionTone.readableOn(
                Theme.of(context).colorScheme.onSurface,
                SectionTone.joy.background(context)),
          ),
          iconTheme: const IconThemeData(size: 32),
          toolbarHeight: 64,
          title: Text('Juegos',
              style: _leisureText(context, weight: FontWeight.w700)),
        ),
        body: SafeArea(top: false, child: child),
      );
}

class _LeisureViewport extends StatelessWidget {
  const _LeisureViewport({required this.builder});
  final List<Widget> Function(BuildContext, double) builder;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: SectionTone.joy.background(context),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: LayoutBuilder(builder: (context, limits) {
              return DefaultTextStyle(
                style: _leisureText(context,
                    color: SectionTone.readableOn(
                        Theme.of(context).colorScheme.onSurface,
                        SectionTone.joy.background(context))),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
                  children: builder(context, limits.maxWidth - 24),
                ),
              );
            }),
          ),
        ),
      );
}

class _LeisureHeading extends StatelessWidget {
  const _LeisureHeading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Text(text,
            style: _leisureText(context, size: 32, weight: FontWeight.w800)),
      );
}

class _LeisureButton extends StatelessWidget {
  const _LeisureButton(this.label, this.onPressed,
      {this.primary = false,
      this.selected = false,
      this.compact = false,
      this.semantics,
      super.key});
  final String label;
  final VoidCallback? onPressed;
  final bool primary, selected, compact;
  final String? semantics;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final colors = Theme.of(context).colorScheme;
    Color fill(Set<WidgetState> states) => states.contains(WidgetState.disabled)
        ? colors.surfaceContainerHighest
        : selected
            ? colors.secondaryContainer
            : primary
                ? colors.primary
                : colors.surface;
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(64, 64)),
      padding: WidgetStatePropertyAll(compact
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
      shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
      textStyle: WidgetStatePropertyAll(
          _leisureText(context, weight: FontWeight.w700)),
      foregroundColor: WidgetStateProperty.resolveWith((states) =>
          SectionTone.readableOn(
              primary && !selected && !states.contains(WidgetState.disabled)
                  ? colors.onPrimary
                  : colors.onSurface,
              fill(states))),
      backgroundColor: WidgetStateProperty.resolveWith(fill),
      side: WidgetStateProperty.resolveWith((states) => BorderSide(
          color: states.contains(WidgetState.focused)
              ? colors.onSurface
              : colors.outline,
          width: states.contains(WidgetState.focused) || selected ? 3 : 1)),
      splashFactory: reduce ? NoSplash.splashFactory : null,
      animationDuration:
          reduce ? Duration.zero : const Duration(milliseconds: 180),
    );
    return Semantics(
      selected: selected ? true : null,
      child: OutlinedButton(
        style: style,
        onPressed: onPressed,
        child:
            Text(label, semanticsLabel: semantics, textAlign: TextAlign.center),
      ),
    );
  }
}

class _LiveText extends StatelessWidget {
  const _LiveText(this.text, {this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Text(text,
            style:
                _leisureText(context, weight: FontWeight.w700, color: color)),
      );
}

Widget _controls(List<Widget> children) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Wrap(spacing: 8, runSpacing: 8, children: children),
    );

class _RoundFeedback extends ConsumerWidget {
  const _RoundFeedback(this.activity, this.text,
      {this.won = false, this.level = 0, this.suggestion});
  final Activity activity;
  final String text;
  final bool won;
  final int level;
  final String? suggestion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wins =
        ref.watch(entertainmentProgressProvider).winsAt(activity, level);
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (won) ...[
            ExcludeSemantics(
                child: TweenAnimationBuilder<double>(
              duration:
                  reduce ? Duration.zero : const Duration(milliseconds: 220),
              tween: Tween(begin: .88, end: 1),
              builder: (context, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: Text('🌟', style: _leisureText(context, size: 26)),
            )),
            const SizedBox(width: 8),
          ],
          Expanded(
              child: _LiveText(
            won && wins >= 2 && suggestion != null
                ? '$text\n$suggestion'
                : text,
          )),
        ],
      ),
    );
  }
}

void _win(WidgetRef ref, Activity activity, [int level = 0]) {
  unawaited(ref.read(entertainmentProgressProvider).recordWin(activity, level));
}
