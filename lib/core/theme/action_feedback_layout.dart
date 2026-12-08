import 'package:flutter/material.dart';

/// Puts action results outside scrolling content, even after a draft disappears.
class ActionFeedbackLayout extends StatelessWidget {
  const ActionFeedbackLayout({
    super.key,
    required this.body,
    required this.message,
    this.messageKey,
    this.detail,
    this.actions,
  });

  final Widget body;
  final String? message;
  final Key? messageKey;
  final String? detail;
  final Widget? actions;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, bounds) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: body),
            if (message != null || detail != null)
              SafeArea(
                top: false,
                bottom: actions == null,
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  label: [message, detail].whereType<String>().join('\n'),
                  child: ExcludeSemantics(
                    child: Material(
                      color: Theme.of(context).colorScheme.surfaceContainerHigh,
                      child: ConstrainedBox(
                        constraints:
                            BoxConstraints(maxHeight: bounds.maxHeight * .4),
                        child: SingleChildScrollView(
                          primary: false,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (message case final text?)
                                Text(text, key: messageKey),
                              if (detail case final text?) ...[
                                if (message != null) const SizedBox(height: 8),
                                Text(text),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (actions case final footer?) footer,
          ],
        ),
      );
}
