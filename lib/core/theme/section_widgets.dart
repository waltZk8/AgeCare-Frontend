import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'app_colors.dart';
export 'app_colors.dart' show SectionTone;

/// Tone is decorative. Clinical labels and status colors are independent.
class SectionSurface extends StatelessWidget {
  const SectionSurface({
    super.key,
    required this.tone,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.blurFixedChrome = false,
    this.radius = const BorderRadius.all(Radius.circular(16)),
  });

  final SectionTone tone;
  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Use only for small, fixed chrome. List surfaces use the default.
  final bool blurFixedChrome;
  final BorderRadius radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final highContrast = MediaQuery.highContrastOf(context);
    final dark = scheme.brightness == Brightness.dark;
    final accent = tone.accent(context);
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        color: highContrast
            ? scheme.surface
            : dark
                ? tone.tint(context).withValues(alpha: .76)
                : Colors.white.withValues(alpha: .7),
        borderRadius: radius,
        border: Border.all(
          color:
              highContrast ? scheme.onSurface : accent.withValues(alpha: .26),
          width: highContrast ? 2 : 1,
        ),
        boxShadow: highContrast
            ? const []
            : [
                BoxShadow(
                    color: accent.withValues(alpha: dark ? 0 : .10),
                    blurRadius: 8,
                    offset: const Offset(0, 2))
              ],
      ),
      child: Padding(padding: padding, child: child),
    );
    if (!blurFixedChrome || highContrast) return surface;
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
        child: surface,
      ),
    );
  }
}

class SectionHeading extends StatelessWidget {
  const SectionHeading({
    super.key,
    required this.title,
    required this.icon,
    required this.tone,
    this.description,
    this.compact = false,
    this.singleLine = false,
  });

  final String title;
  final IconData icon;
  final SectionTone tone;
  final String? description;
  final bool compact;
  final bool singleLine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tint = tone.tint(context);
    final foreground = tone.accent(context, on: tint);
    return Row(children: [
      ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: foreground,
            borderRadius: BorderRadius.circular(compact ? 10 : 14),
          ),
          child: Padding(
            padding: EdgeInsets.all(compact ? 5 : 8),
            child: Icon(icon,
                size: compact ? 18 : 24,
                color: SectionTone.readableOn(Colors.white, foreground)),
          ),
        ),
      ),
      SizedBox(width: compact ? 8 : 12),
      Expanded(
          child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
              header: true,
              child: Text(
                title,
                maxLines: singleLine ? 1 : null,
                overflow: singleLine ? TextOverflow.ellipsis : null,
                style: (compact
                        ? theme.textTheme.titleMedium
                        : theme.textTheme.headlineSmall)
                    ?.copyWith(color: foreground, fontWeight: FontWeight.w800),
              )),
          if (description case final text?)
            Text(text,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: colors.onSurface)),
        ],
      )),
    ]);
  }
}

/// Physical decode width, with a ceiling for large displays.
int sectionImageWidth(BuildContext context, double logicalWidth) =>
    (logicalWidth * MediaQuery.devicePixelRatioOf(context))
        .ceil()
        .clamp(1, 2048);

/// Short route transitions, with platform navigation semantics retained.
class SectionPageTransitions extends PageTransitionsBuilder {
  const SectionPageTransitions();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 180);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 160);

  @override
  Widget buildTransitions<T>(
      PageRoute<T> route,
      BuildContext context,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
      Widget child) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return FadeTransition(opacity: animation, child: child);
  }
}

class SectionCupertinoTransitions extends CupertinoPageTransitionsBuilder {
  const SectionCupertinoTransitions();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 220);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 180);

  @override
  Widget buildTransitions<T>(
      PageRoute<T> route,
      BuildContext context,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
      Widget child) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return super
        .buildTransitions(route, context, animation, secondaryAnimation, child);
  }
}
