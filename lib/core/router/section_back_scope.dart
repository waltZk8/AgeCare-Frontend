import 'package:flutter/material.dart';

/// Inline editors handle Back before the workspace's section history.
class SectionBackController {
  final _handlers = <_SectionBackHandlerState>[];
  Future<bool> handle() async {
    for (final entry in _handlers.reversed.toList()) {
      if (entry.mounted && entry.widget.enabled) {
        await entry.widget.onBack();
        return true;
      }
    }
    return false;
  }
}

class SectionBackScope extends InheritedWidget {
  const SectionBackScope(
      {super.key, required this.controller, required super.child});
  final SectionBackController controller;
  @override
  bool updateShouldNotify(SectionBackScope oldWidget) =>
      controller != oldWidget.controller;
}

class SectionBackHandler extends StatefulWidget {
  const SectionBackHandler(
      {super.key,
      required this.enabled,
      required this.onBack,
      required this.child});
  final bool enabled;
  final Future<void> Function() onBack;
  final Widget child;
  @override
  State<SectionBackHandler> createState() => _SectionBackHandlerState();
}

class _SectionBackHandlerState extends State<SectionBackHandler> {
  SectionBackController? _controller;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = context
        .dependOnInheritedWidgetOfExactType<SectionBackScope>()
        ?.controller;
    if (_controller == next) return;
    _controller?._handlers.remove(this);
    _controller = next;
    _controller?._handlers.add(this);
  }

  @override
  void dispose() {
    _controller?._handlers.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
