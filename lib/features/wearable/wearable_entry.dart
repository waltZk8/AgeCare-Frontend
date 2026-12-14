import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/section_widgets.dart';
import 'wearable_card.dart';
import 'wearable_repository.dart';

final _initialStatusProvider = FutureProvider.autoDispose
    .family<WearableStatus, (String, Key?)>(
        (ref, scope) => ref.watch(wearableRepositoryProvider(scope.$1)).status());

class WearableEntry extends ConsumerStatefulWidget {
  const WearableEntry({
    super.key,
    required this.patientId,
    required this.onSynchronized,
  });

  final String patientId;
  final VoidCallback onSynchronized;

  @override
  ConsumerState<WearableEntry> createState() => _WearableEntryState();
}

class _WearableEntryState extends ConsumerState<WearableEntry> {
  MaterialPageRoute<void>? _route;
  bool _opened = false;
  // La clave de Inicio distingue ficha, cuenta y perfil.
  (String, Key?) get _scope => (widget.patientId, widget.key);

  Future<void> _open() async {
    if (_route != null) return;
    final patientId = widget.patientId;
    final initialStatus =
        _opened ? null : ref.read(_initialStatusProvider(_scope).future);
    _opened = true;
    final route = MaterialPageRoute<void>(builder: (context) {
      final largeText = MediaQuery.textScalerOf(context).scale(20) > 28;
      return Scaffold(
        appBar: AppBar(
          leading: const BackButton(),
          toolbarHeight: largeText ? 96 : null,
          title: const Text('Reloj inteligente', maxLines: 2),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                WearableCard(
                  key: ValueKey(patientId),
                  patientId: patientId,
                  initialStatus: initialStatus,
                  onSynchronized: () {
                    if (mounted) widget.onSynchronized();
                  },
                ),
              ],
            ),
          ),
        ),
      );
    });
    _route = route;
    await Navigator.of(context).push(route);
    _route = null;
  }

  @override
  void dispose() {
    final route = _route;
    if (route != null) {
      // La ficha puede cambiar mientras la ruta de Inicio se está reconstruyendo.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Mantiene la consulta inicial del reloj al entrar a Inicio.
    ref.watch(_initialStatusProvider(_scope).select((_) => null));
    final accent = SectionTone.health.accent(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        key: const Key('elder-smart-watch'),
        minTileHeight: 64,
        leading: DecoratedBox(
          decoration: BoxDecoration(
              color: accent, borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.all(9),
            child: Icon(Icons.watch_rounded,
                color: SectionTone.readableOn(Colors.white, accent)),
          ),
        ),
        title: Text(
          'Reloj inteligente',
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: _open,
      ),
    );
  }
}
