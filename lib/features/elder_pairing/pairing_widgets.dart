import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

const pairingBackground = Color(0xFFF7F4EE);
const pairingInk = Color(0xFF12283F);
const pairingSecondary = Color(0xFF5B6573);
const pairingTeal = Color(0xFF0E7C7B);
const _border = Color(0xFFE3DED4);

TextStyle pairingText(BuildContext context,
    {double size = 20, bool strong = false, Color color = pairingInk}) {
  final theme = Theme.of(context).textTheme;
  final base = size >= 28 ? theme.headlineSmall : theme.bodyLarge;
  return (base ?? const TextStyle()).copyWith(
      fontSize: size,
      height: 1.3,
      fontWeight: strong ? FontWeight.w700 : null,
      color: color);
}

class PairingPage extends StatelessWidget {
  const PairingPage({
    required this.title,
    required this.onBack,
    required this.children,
    this.maxWidth = 760,
    super.key,
  });
  final String title;
  final VoidCallback? onBack;
  final List<Widget> children;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: pairingBackground,
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: PairingButton('Volver', onBack),
                  ),
                  const SizedBox(height: 16),
                  Semantics(
                    header: true,
                    child: Text(title,
                        style: pairingText(context, size: 32, strong: true)),
                  ),
                  const SizedBox(height: 16),
                  ...children,
                ],
              ),
            ),
          ),
        ),
      );
}

class PairingCard extends StatelessWidget {
  const PairingCard({required this.children, super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.surfaceCard,
          border: Border.all(color: _border),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: DefaultTextStyle(
            style: pairingText(context),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: children),
          ),
        ),
      );
}

class PairingButton extends StatelessWidget {
  const PairingButton(this.label, this.onPressed,
      {this.primary = false, super.key});
  final String label;
  final VoidCallback? onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 64),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        backgroundColor: primary ? pairingTeal : AppColors.surfaceCard,
        foregroundColor: primary ? Colors.white : pairingInk,
        disabledBackgroundColor: pairingBackground,
        disabledForegroundColor: pairingSecondary,
        side: const BorderSide(color: pairingTeal),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: pairingText(context, strong: true),
        animationDuration:
            reduce ? Duration.zero : const Duration(milliseconds: 180),
        splashFactory: reduce ? NoSplash.splashFactory : null,
      ).copyWith(
        side: WidgetStateProperty.resolveWith((states) => BorderSide(
            color:
                states.contains(WidgetState.focused) ? pairingInk : pairingTeal,
            width: states.contains(WidgetState.focused) ? 3 : 1)),
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
  }
}

class PairingMessage extends StatelessWidget {
  const PairingMessage(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child:
            Text(message, style: pairingText(context, color: pairingSecondary)),
      );
}
