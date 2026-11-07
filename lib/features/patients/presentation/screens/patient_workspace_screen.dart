import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/domain/enums.dart';
import '../../../photos/photos_panel.dart';
import '../../../auth/presentation/providers/session_provider.dart';
import '../../../chat/presentation/chat_panel.dart';
import '../../../chat/presentation/members_panel.dart';
import '../../../routine/presentation/routine_panel.dart';
import '../../../controls/presentation/health_panel.dart';
import '../providers/patients_providers.dart';
import 'patient_detail_screen.dart';

class PatientWorkspaceScreen extends ConsumerStatefulWidget {
  final String patientId;
  final String? initialSection;
  const PatientWorkspaceScreen(
      {super.key, required this.patientId, this.initialSection});
  @override
  ConsumerState<PatientWorkspaceScreen> createState() =>
      _PatientWorkspaceState();
}

class _PatientWorkspaceState extends ConsumerState<PatientWorkspaceScreen>
    with WidgetsBindingObserver {
  int _index = 0;
  bool _denied = false, _hasDraft = false;
  @override
  void initState() {
    super.initState();
    _index = switch (widget.initialSection) {
      'chat' => 1,
      'agenda' => 3,
      'health' => 4,
      _ => 0
    };
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_denied &&
        _index != 1 &&
        _index != 3 &&
        _index != 4) {
      ref.invalidate(patientDetailProvider(widget.patientId));
    }
  }

  void _lostAccess() {
    if (!mounted) return;
    setState(() {
      _denied = true;
      _hasDraft = false;
    });
    ref.invalidate(myPatientsProvider);
    ref.invalidate(patientDetailProvider(widget.patientId));
  }

  Future<bool> _canLeave() async {
    if (!_hasDraft) return true;
    return await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
                    title: const Text('Hay cambios sin guardar'),
                    content: const Text(
                        'Al salir se descartará el borrador o su reintento en este dispositivo. Si intentaste guardar o enviar, la acción puede haberse realizado en el servidor.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Seguir aquí')),
                      TextButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Salir de todos modos'))
                    ])) ??
        false;
  }

  Future<void> _select(int next) async {
    if (next == _index || !await _canLeave() || !mounted) return;
    setState(() {
      _index = next;
      _hasDraft = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final patient = ref.watch(patientDetailProvider(widget.patientId));
    final userId = ref.watch(sessionProvider).valueOrNull?.id;
    final membership = ref
        .watch(myPatientsProvider)
        .valueOrNull
        ?.where((p) => p.id == widget.patientId)
        .firstOrNull;
    final elder =
        (patient.valueOrNull?.role ?? membership?.role) == RoleType.elder;
    ref.listen(patientDetailProvider(widget.patientId), (before, after) {
      final previous = before?.valueOrNull?.role;
      final next = after.valueOrNull?.role;
      if (previous != null && next != null && previous != next) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            setState(() {
              _index = 0;
              _hasDraft = false;
            });
          }
        });
      }
    });
    final displayIndex = !elder && _index == 5 ? 0 : _index;

    final available =
        !_denied && patient.hasValue && !patient.hasError && !patient.isLoading;
    return PopScope(
        canPop: !_hasDraft,
        onPopInvokedWithResult: (didPop, result) async {
          if (didPop || !await _canLeave() || !mounted) return;
          setState(() => _hasDraft = false);
          if (context.mounted) context.pop();
        },
        child: Scaffold(
          floatingActionButton: available && !_hasDraft
              ? FloatingActionButton.extended(
                  tooltip: 'Consultar el asistente de este círculo',
                  onPressed: () =>
                      context.push('/patients/${widget.patientId}/assistant'),
                  icon: const Icon(Icons.auto_awesome_outlined),
                  label: const Text('Asistente'))
              : null,
          appBar: AppBar(
              leading: elder && displayIndex != 0
                  ? IconButton(
                      key: const Key('elder-menu'),
                      tooltip: 'Menú principal',
                      icon: const Icon(Icons.arrow_back),
                      onPressed: () => _select(0))
                  : null,
              title: Text(available
                  ? patient.requireValue.fullName
                  : 'Círculo de cuidado'),
              actions: [
                IconButton(
                    tooltip: 'Mis círculos',
                    icon: const Icon(Icons.home_outlined),
                    onPressed: () async {
                      if (await _canLeave() && context.mounted) {
                        context.go('/shell');
                      }
                    })
              ]),
          bottomNavigationBar: available && !elder
              ? NavigationBar(
                  selectedIndex: displayIndex,
                  labelBehavior: MediaQuery.textScalerOf(context).scale(12) > 16
                      ? NavigationDestinationLabelBehavior.onlyShowSelected
                      : NavigationDestinationLabelBehavior.alwaysShow,
                  onDestinationSelected: _select,
                  destinations: const [
                      NavigationDestination(
                          key: Key('circle-tab-record'),
                          icon: Icon(Icons.assignment_outlined),
                          label: 'Ficha'),
                      NavigationDestination(
                          key: Key('circle-tab-chat'),
                          icon: Icon(Icons.chat_bubble_outline),
                          label: 'Chat'),
                      NavigationDestination(
                          key: Key('circle-tab-members'),
                          icon: Icon(Icons.group_outlined),
                          label: 'Integrantes'),
                      NavigationDestination(
                          key: Key('circle-tab-agenda'),
                          icon: Icon(Icons.calendar_month_outlined),
                          label: 'Agenda'),
                      NavigationDestination(
                          key: Key('circle-tab-health'),
                          icon: Icon(Icons.health_and_safety_outlined),
                          label: 'Salud'),
                    ])
              : null,
          body: Padding(
              padding:
                  EdgeInsets.only(bottom: available && !_hasDraft ? 80 : 0),
              child: _denied
                  ? _blocked(
                      'Este círculo ya no está disponible para tu cuenta.')
                  : patient.when(
                      skipLoadingOnRefresh: false,
                      skipLoadingOnReload: false,
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (e, _) => _blocked(e is ApiException
                          ? e.message
                          : 'No pudimos comprobar el acceso a esta ficha.'),
                      data: (_) => KeyedSubtree(
                          key: ValueKey(
                              '$userId:${widget.patientId}:${patient.valueOrNull?.role}:$displayIndex'),
                          child: switch (displayIndex) {
                            1 => ChatPanel(
                                patientId: widget.patientId,
                                onAccessLost: _lostAccess,
                                onDraftChanged: (value) {
                                  if (mounted && _hasDraft != value) {
                                    setState(() => _hasDraft = value);
                                  }
                                }),
                            2 => MembersPanel(
                                patientId: widget.patientId,
                                onAccessLost: _lostAccess),
                            3 => RoutinePanel(
                                patientId: widget.patientId,
                                onAccessLost: _lostAccess,
                                onDraftChanged: (value) {
                                  if (mounted && _hasDraft != value) {
                                    setState(() => _hasDraft = value);
                                  }
                                }),
                            5 => PhotosPanel(
                                patientId: widget.patientId,
                                onAccessLost: _lostAccess,
                                onDraftChanged: (v) {
                                  if (mounted && _hasDraft != v) {
                                    setState(() => _hasDraft = v);
                                  }
                                }),
                            4 => HealthPanel(
                                patientId: widget.patientId,
                                onAccessLost: _lostAccess,
                                onDraftChanged: (value) {
                                  if (mounted && _hasDraft != value) {
                                    setState(() => _hasDraft = value);
                                  }
                                }),
                            _ => elder
                                ? ElderMenu(onSelect: _select)
                                : PatientDetailScreen(
                                    patientId: widget.patientId,
                                    embedded: true),
                          }))),
        ));
  }

  Widget _blocked(String message) => Center(
      child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(message),
            const SizedBox(height: 16),
            OutlinedButton(
                onPressed: () {
                  ref.invalidate(myPatientsProvider);
                  context.go('/shell');
                },
                child: const Text('Volver y actualizar círculos'))
          ])));
}

/// Mismos recursos y permisos; navegación sencilla para el adulto mayor.
class ElderMenu extends StatelessWidget {
  final ValueChanged<int> onSelect;
  const ElderMenu({super.key, required this.onSelect});
  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, limits) {
        final width = limits.maxWidth - 40;
        final wide = width >= 600;
        final buttons = [
          (
            1,
            'Hablar con mi familia',
            Icons.chat_bubble_outline,
            'circle-tab-chat'
          ),
          (5, 'Ver fotografías', Icons.photo_library_outlined, 'elder-photos'),
          (
            3,
            'Mis actividades',
            Icons.calendar_month_outlined,
            'circle-tab-agenda'
          ),
          (
            4,
            'Ver mis cuidados',
            Icons.health_and_safety_outlined,
            'circle-tab-health'
          ),
        ];
        return SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('¿Qué quieres hacer?',
                      style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 24),
                  Wrap(spacing: 16, runSpacing: 16, children: [
                    for (final b in buttons)
                      SizedBox(
                          width: wide ? (width - 16) / 2 : width,
                          child: ElevatedButton.icon(
                              key: Key(b.$4),
                              style: ElevatedButton.styleFrom(
                                  minimumSize: const Size(0, 112),
                                  padding: const EdgeInsets.all(20)),
                              onPressed: () => onSelect(b.$1),
                              icon: Icon(b.$3, size: 36),
                              label: Text(b.$2,
                                  style: const TextStyle(fontSize: 22),
                                  textAlign: TextAlign.center)))
                  ])
                ]));
      });
}
