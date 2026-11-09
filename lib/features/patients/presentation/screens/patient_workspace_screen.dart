import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'elder_games.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/domain/enums.dart';
import '../../../photos/photos_panel.dart';
import '../../../auth/presentation/providers/session_provider.dart';
import '../../../chat/presentation/chat_panel.dart';
import '../../../chat/presentation/members_panel.dart';
import '../../../routine/presentation/routine_panel.dart';
import '../../../controls/presentation/health_panel.dart';
import '../../../assistant/assistant_screen.dart';
import '../../../settings/more_screen.dart';
import '../../../notifications/notifications_screen.dart';
import '../../domain/patient_model.dart';
import '../providers/patients_providers.dart';
import 'circle_overview.dart';
import 'circle_sections.dart';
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
  String? _chatDraft;
  String? _chatTemplate;
  int _healthSection = 0;
  bool _showDoseList = false;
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
      _chatDraft = null;
    });
    ref.invalidate(myPatientsProvider);
    ref.invalidate(patientDetailProvider(widget.patientId));
  }

  Future<bool> _canLeave() async {
    if (!_hasDraft) return true;
    return await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
                    title: Text(_index == 1
                        ? 'Tienes un mensaje pendiente'
                        : 'Hay cambios sin guardar'),
                    content: Text(_index == 1
                        ? 'Puedes volver al chat para continuar o salir y descartar el borrador. Si ya intentaste enviarlo, revisa el chat para comprobar si llegó.'
                        : 'Si sales, se descartarán los cambios que aún estén en este dispositivo.'),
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

  Future<void> _select(int next,
      {String? draft,
      String? template,
      int healthSection = 0,
      bool showDoseList = false}) async {
    if (next == _index) return;
    if (next == 8) {
      await context.push('/marketplace');
      return;
    }
    if (!await _canLeave() || !mounted) return;
    setState(() {
      _index = next;
      _healthSection = healthSection;
      _showDoseList = showDoseList;
      _chatDraft = draft;
      _chatTemplate = template;
      _hasDraft = draft != null;
    });
  }

  void _openAssistant() {
    showDialog<void>(
      context: context,
      builder: (context) => LayoutBuilder(
        builder: (context, bounds) => Dialog(
          alignment: AlignmentDirectional.bottomEnd,
          insetPadding: const EdgeInsets.all(12),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: 480,
            height: bounds.maxHeight < 480
                ? bounds.maxHeight
                : (bounds.maxHeight * .72).clamp(345.0, 610.0),
            child: AssistantScreen(patientId: widget.patientId, inSheet: true),
          ),
        ),
      ),
    );
  }

  Future<void> _pickCircle(List<PatientModel> circles) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 680),
      builder: (sheet) => FractionallySizedBox(
        heightFactor: .72,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Text('Cambiar de círculo',
                  style: Theme.of(sheet).textTheme.headlineSmall),
              const SizedBox(height: 12),
              for (final circle in circles)
                Card(
                  child: ListTile(
                    title: Text(circle.fullName),
                    leading:
                        const CircleAvatar(child: Icon(Icons.person_outline)),
                    subtitle: Text(circle.id == widget.patientId
                        ? 'Círculo activo'
                        : 'Círculo de cuidado'),
                    trailing: Icon(circle.id == widget.patientId
                        ? Icons.check
                        : Icons.chevron_right),
                    onTap: () => Navigator.pop(sheet, circle.id),
                  ),
                ),
              TextButton.icon(
                onPressed: () => Navigator.pop(sheet, 'all'),
                icon: const Icon(Icons.groups_outlined),
                label: const Text('Ver todos los círculos e invitaciones'),
              ),
            ],
          ),
        ),
      ),
    );
    if (selected == null || selected == widget.patientId || !mounted) return;
    if (!await _canLeave() || !mounted) return;
    context.go(selected == 'all' ? '/shell?circles=1' : '/patients/$selected');
  }

  Widget _communicationTabs(int active) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            ChoiceChip(
              label: const Text('💬 Mensajes'),
              selected: active == 1,
              onSelected: (_) => _select(1),
            ),
            ChoiceChip(
              label: const Text('🖼️ Fotos'),
              selected: active == 5,
              onSelected: (_) => _select(5),
            ),
            ActionChip(
              avatar: const Icon(Icons.auto_awesome_outlined),
              label: const Text('Asistente IA'),
              onPressed: _hasDraft ? null : _openAssistant,
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final patient = ref.watch(patientDetailProvider(widget.patientId));
    final userId = ref.watch(sessionProvider).valueOrNull?.id;
    final circles =
        ref.watch(myPatientsProvider).valueOrNull ?? const <PatientModel>[];
    final membership =
        circles.where((p) => p.id == widget.patientId).firstOrNull;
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
              _chatDraft = null;
            });
          }
        });
      }
    });
    final displayIndex = !elder && _index == 10 ? 0 : _index;
    final profile = ref.watch(sessionProvider).valueOrNull?.profile;
    final family = !elder && profile == RoleType.family;
    final caregiver = !elder && profile == RoleType.caregiver;
    final wireframeTabs = family || caregiver;
    final tabs = wireframeTabs
        ? [0, caregiver ? 9 : 4, 1, 8, 6]
        : elder
            ? const [0, 2, 5, 10, 6]
            : const [0, 2, 1, 3, 6];
    final tab = tabs.indexOf(
      caregiver && displayIndex == 4
          ? 9
          : wireframeTabs && displayIndex == 5
              ? 1
              : displayIndex,
    );

    final available =
        !_denied && patient.hasValue && !patient.hasError && !patient.isLoading;
    final viewport = MediaQuery.sizeOf(context);
    final notices =
        available && family ? ref.watch(noticesFeedProvider).valueOrNull : null;
    final unread = notices?['unread'];
    final compactLandscape =
        viewport.width > viewport.height && viewport.height < 480;
    final showAssistant = available &&
        !_hasDraft &&
        displayIndex != 6 &&
        MediaQuery.viewInsetsOf(context).bottom == 0;
    final assistantInToolbar = showAssistant && compactLandscape;
    const assistantTooltip = 'Consultar el asistente de este círculo';
    return PopScope(
        canPop: !_hasDraft,
        onPopInvokedWithResult: (didPop, result) async {
          if (didPop || !await _canLeave() || !mounted) return;
          setState(() => _hasDraft = false);
          if (context.mounted) context.pop();
        },
        child: Scaffold(
          floatingActionButton: showAssistant && !assistantInToolbar
              ? FloatingActionButton.small(
                  tooltip: assistantTooltip,
                  onPressed: _openAssistant,
                  child: const Icon(Icons.auto_awesome_outlined))
              : null,
          appBar: AppBar(
              title: available && wireframeTabs
                  ? InkWell(
                      onTap: () => _pickCircle(circles),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(children: [
                          CircleAvatar(
                            radius: 16,
                            child: Text(
                              patient.requireValue.fullName.characters
                                      .firstOrNull
                                      ?.toUpperCase() ??
                                  'A',
                              textScaler: TextScaler.noScaling,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(patient.requireValue.fullName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        Theme.of(context).textTheme.titleSmall),
                                if (MediaQuery.textScalerOf(context)
                                        .scale(12) <=
                                    17)
                                  Text('Cambiar de círculo',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall),
                              ],
                            ),
                          ),
                          const Icon(Icons.expand_more, size: 18),
                        ]),
                      ),
                    )
                  : Text(
                      available
                          ? 'AgeCare · ${switch (displayIndex) {
                              1 => 'Chat',
                              2 => 'Mi círculo',
                              3 => 'Agenda',
                              4 => 'Salud',
                              5 => 'Fotos',
                              6 => 'Más',
                              7 => 'Ficha de cuidado',
                              10 => 'Juegos',
                              _ => 'Inicio',
                            }}'
                          : 'Círculo de cuidado',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
              actions: [
                if (assistantInToolbar)
                  IconButton(
                    tooltip: assistantTooltip,
                    icon: const Icon(Icons.auto_awesome_outlined),
                    onPressed: _openAssistant,
                  ),
                if (available && !_hasDraft)
                  IconButton(
                    tooltip: 'Avisos',
                    icon: Badge(
                      isLabelVisible: unread is int && unread > 0,
                      label: Text(unread is int && unread > 99
                          ? '99+'
                          : '${unread ?? 0}'),
                      child: const Icon(Icons.notifications_outlined),
                    ),
                    onPressed: () async {
                      if (await _canLeave() && context.mounted) {
                        context.push('/notifications');
                      }
                    },
                  ),
                IconButton(
                    tooltip: 'Mis círculos',
                    icon: const Icon(Icons.groups_outlined),
                    onPressed: () async {
                      if (await _canLeave() && context.mounted) {
                        context.go('/shell?circles=1');
                      }
                    })
              ]),
          bottomNavigationBar: available
              ? NavigationBar(
                  height: compactLandscape ? 62 : null,
                  selectedIndex: tab < 0 ? 0 : tab,
                  onDestinationSelected: (position) => _select(tabs[position]),
                  destinations: [
                      NavigationDestination(
                          key: const Key('circle-tab-record'),
                          icon: const _NavEmoji('🏡'),
                          label: wireframeTabs ? 'Hoy' : 'Inicio'),
                      if (wireframeTabs)
                        NavigationDestination(
                            key: Key(caregiver
                                ? 'circle-tab-register'
                                : 'circle-tab-health'),
                            icon: const _NavEmoji('💙'),
                            label: caregiver ? 'Registrar' : 'Salud')
                      else
                        NavigationDestination(
                            key: const Key('circle-tab-members'),
                            icon: const _NavEmoji('👥'),
                            label: elder ? 'Familia' : 'Círculo'),
                      if (elder)
                        const NavigationDestination(
                            key: Key('circle-tab-photos'),
                            icon: _NavEmoji('🖼️'),
                            label: 'Fotos')
                      else
                        NavigationDestination(
                            key: const Key('circle-tab-chat'),
                            icon: const _NavEmoji('💬'),
                            label: caregiver
                                ? 'Familia'
                                : family && viewport.width >= 550
                                    ? 'Comunicación'
                                    : family
                                        ? 'Mensajes'
                                        : 'Chat'),
                      if (wireframeTabs)
                        NavigationDestination(
                            key: const Key('circle-tab-caregivers'),
                            icon: _NavEmoji(caregiver ? '💼' : '🤝'),
                            label: caregiver ? 'Trabajo' : 'Cuidadoras')
                      else if (elder)
                        const NavigationDestination(
                            key: Key('circle-tab-games'),
                            icon: _NavEmoji('🎲'),
                            label: 'Juegos')
                      else
                        const NavigationDestination(
                            key: Key('circle-tab-agenda'),
                            icon: _NavEmoji('📅'),
                            label: 'Agenda'),
                      const NavigationDestination(
                          key: Key('circle-tab-more'),
                          icon: _NavEmoji('⚙️'),
                          label: 'Más'),
                    ])
              : null,
          body: Padding(
              padding: EdgeInsets.only(
                bottom: showAssistant && !assistantInToolbar ? 48 : 0,
              ),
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
                            1 => Column(children: [
                                if (wireframeTabs) _communicationTabs(1),
                                Expanded(
                                    child: ChatPanel(
                                        patientId: widget.patientId,
                                        allowPhoto: [
                                          RoleType.family,
                                          RoleType.caregiver,
                                          RoleType.elder,
                                        ].contains(membership?.role),
                                        initialDraft: _chatDraft,
                                        initialTemplate: _chatTemplate,
                                        onAccessLost: _lostAccess,
                                        onDraftChanged: (value) {
                                          _chatDraft = null;
                                          if (mounted && _hasDraft != value) {
                                            setState(() => _hasDraft = value);
                                          }
                                        })),
                              ]),
                            2 => Column(children: [
                                if (elder)
                                  Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: FilledButton.tonalIcon(
                                      onPressed: () => _select(1),
                                      icon:
                                          const Icon(Icons.chat_bubble_outline),
                                      label:
                                          const Text('Escribir a mi familia'),
                                    ),
                                  ),
                                if (membership?.isOwner == true)
                                  Padding(
                                    padding:
                                        const EdgeInsets.fromLTRB(16, 4, 16, 8),
                                    child: ListTile(
                                      leading: const Icon(Icons.badge_outlined),
                                      title: const Text(
                                          'Datos de la persona e invitaciones'),
                                      subtitle: const Text(
                                          'El círculo reúne al equipo. La ficha identifica a la persona cuidada.'),
                                      trailing: const Icon(Icons.chevron_right),
                                      onTap: () => _select(7),
                                    ),
                                  ),
                                Expanded(
                                  child: MembersPanel(
                                    patientId: widget.patientId,
                                    onAccessLost: _lostAccess,
                                  ),
                                ),
                              ]),
                            3 => RoutinePanel(
                                patientId: widget.patientId,
                                onAccessLost: _lostAccess,
                                onDraftChanged: (value) {
                                  if (mounted && _hasDraft != value) {
                                    setState(() => _hasDraft = value);
                                  }
                                }),
                            5 => Column(children: [
                                if (wireframeTabs) _communicationTabs(5),
                                Expanded(
                                    child: PhotosPanel(
                                        patientId: widget.patientId,
                                        onAccessLost: _lostAccess,
                                        onDraftChanged: (v) {
                                          if (mounted && _hasDraft != v) {
                                            setState(() => _hasDraft = v);
                                          }
                                        })),
                              ]),
                            4 => HealthPanel(
                                patientId: widget.patientId,
                                initialSection: _healthSection,
                                showDoseList: _showDoseList,
                                onAccessLost: _lostAccess,
                                onDraftChanged: (value) {
                                  if (mounted && _hasDraft != value) {
                                    setState(() => _hasDraft = value);
                                  }
                                }),
                            6 => MoreScreen(
                                embedded: true,
                                onCircle: () => _select(2),
                                onAgenda: () => _select(3),
                              ),
                            7 => PatientDetailScreen(
                                patientId: widget.patientId, embedded: true),
                            9 => CaregiverRegister(
                                onMedication: () => _select(4,
                                    healthSection: 2, showDoseList: true),
                                onControls: () => _select(4),
                                onPhoto: () => _select(5),
                                onMessage: (value) =>
                                    _select(1, template: value),
                              ),
                            10 => const ElderGames(),
                            _ => CircleHome(
                                patientId: widget.patientId,
                                name: elder
                                    ? ref
                                            .watch(sessionProvider)
                                            .valueOrNull
                                            ?.fullName ??
                                        patient.requireValue.fullName
                                    : patient.requireValue.fullName,
                                elder: elder,
                                family: family,
                                caregiver: caregiver,
                                compact: compactLandscape,
                                showCaregivers: profile == RoleType.family ||
                                    profile == RoleType.caregiver,
                                onSelect: _select,
                                onAssistant: _openAssistant,
                                onVitals: () => _select(4, healthSection: 3),
                                onMedication: () => _select(4,
                                    healthSection: 2, showDoseList: true),
                                unread: unread is int ? unread : 0,
                                onMood: (value) =>
                                    _select(1, draft: 'Hoy me siento $value.'),
                              ),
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
                  context.go('/shell?circles=1');
                },
                child: const Text('Volver y actualizar círculos'))
          ])));
}

class _NavEmoji extends StatelessWidget {
  const _NavEmoji(this.symbol);
  final String symbol;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Text(symbol,
            textScaler: TextScaler.noScaling,
            style: const TextStyle(fontSize: 21, height: 1.1)),
      );
}

class CircleHome extends StatelessWidget {
  final String patientId;
  final String name;
  final bool elder;
  final bool family;
  final bool caregiver;
  final bool compact;
  final bool showCaregivers;
  final ValueChanged<int> onSelect;
  final VoidCallback? onAssistant;
  final VoidCallback? onVitals;
  final VoidCallback? onMedication;
  final ValueChanged<String>? onMood;
  final int unread;
  const CircleHome({
    super.key,
    required this.patientId,
    required this.name,
    required this.elder,
    this.family = false,
    this.caregiver = false,
    this.compact = false,
    required this.showCaregivers,
    required this.onSelect,
    this.onAssistant,
    this.onVitals,
    this.onMedication,
    this.onMood,
    this.unread = 0,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final suiteRole = family || caregiver;
    final actions = [
      (
        '💬',
        elder ? 'Familia' : 'Chat del círculo',
        elder ? 'Hablar con mi familia' : 'Mensajes y novedades',
        'home-chat',
        () => onSelect(1)
      ),
      if (elder)
        (
          '🖼️',
          'Fotos',
          'Ver fotos de mi familia',
          'elder-photos',
          () => onSelect(5)
        ),
      if (elder)
        (
          '📻',
          'Juegos',
          'Memoria, chistes y adivinanzas',
          'elder-entertainment',
          () => onSelect(10)
        ),
      (
        '📅',
        elder ? 'Mis actividades' : 'Agenda de cuidado',
        'Horarios y actividades',
        suiteRole || elder ? 'circle-tab-agenda' : 'home-agenda',
        () => onSelect(3)
      ),
      if (!family)
        (
          '💙',
          elder ? 'Mis cuidados' : 'Salud y cuidados',
          'Medicamentos y controles',
          'circle-tab-health',
          () => onSelect(4)
        ),
      if (showCaregivers)
        (
          '🤝',
          'Cuidadoras y cuidadores',
          'Buscar apoyo y ver mis consultas',
          'home-caregivers',
          () => context.push('/marketplace')
        ),
      if (!elder)
        (
          '👥',
          'Mi círculo',
          'Personas que acompañan',
          suiteRole ? 'circle-tab-members' : 'home-circle',
          () => onSelect(2)
        ),
    ];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, compact ? 4 : 12, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(elder ? '¡Hola, $name!' : 'Hoy',
                  style: theme.textTheme.headlineMedium
                      ?.copyWith(fontWeight: FontWeight.w800)),
              if (!compact)
                Text(
                    MaterialLocalizations.of(context)
                        .formatFullDate(DateTime.now()),
                    style: theme.textTheme.bodyMedium),
              const SizedBox(height: 12),
              if (elder && onMood != null)
                Card(
                  color: colors.errorContainer,
                  child: ListTile(
                    leading: Icon(Icons.sos, color: colors.onErrorContainer),
                    title: Text('Necesito ayuda',
                        style: TextStyle(color: colors.onErrorContainer)),
                    subtitle: Text('Abre las opciones de apoyo',
                        style: TextStyle(color: colors.onErrorContainer)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      final draft = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          scrollable: true,
                          title: const Text('Necesito ayuda'),
                          content: const Text(
                            'Si necesitas ayuda urgente, usa el teléfono para llamar al servicio local de emergencias. En AgeCare puedes preparar un mensaje para tu círculo y enviarlo desde el chat. Este mensaje no es un aviso de emergencia.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Volver'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(context, true),
                              child: const Text('Preparar mensaje'),
                            ),
                          ],
                        ),
                      );
                      if (context.mounted && draft == true) {
                        onMood?.call('Necesito ayuda. ¿Pueden contactarme?');
                      }
                    },
                  ),
                ),
              if (family) ...[
                Card(
                  color: unread > 0
                      ? colors.tertiaryContainer
                      : colors.primaryContainer,
                  child: ListTile(
                    leading: const Icon(Icons.notifications_outlined),
                    title: Text(unread > 0
                        ? 'Avisos sin leer: $unread'
                        : 'Avisos de tu cuenta'),
                    subtitle: const Text('Mensajes, invitaciones y novedades'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push('/notifications'),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (suiteRole) ...[
                Text('Círculo activo', style: theme.textTheme.titleSmall),
                Card(
                  child: ListTile(
                    leading:
                        const CircleAvatar(child: Icon(Icons.favorite_border)),
                    title: Text(name, style: theme.textTheme.titleMedium),
                    subtitle: const Text('Medicamentos, controles y monitoreo'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => onSelect(4),
                  ),
                ),
                const SizedBox(height: 12),
                if (family && onVitals != null)
                  CircleVitalsPreview(patientId: patientId, onTap: onVitals!),
                CircleOverview(
                  patientId: patientId,
                  onMedication: caregiver ? onMedication : null,
                ),
                if (onAssistant != null)
                  Card(
                    color: colors.primaryContainer,
                    child: ListTile(
                      leading: const Icon(Icons.auto_awesome_outlined),
                      title: const Text('Preguntar al asistente'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: onAssistant,
                    ),
                  ),
                const SizedBox(height: 14),
                Text('Accesos del círculo', style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
              ],
              if (elder && !compact && onMood != null) _moodCard(context),
              LayoutBuilder(builder: (context, box) {
                final wide = box.maxWidth >= 600;
                return Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    for (final (emoji, title, hint, id, action) in actions)
                      SizedBox(
                        width: wide ? (box.maxWidth - 10) / 2 : box.maxWidth,
                        child: Card(
                          margin: EdgeInsets.zero,
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            key: Key(id),
                            minTileHeight: 64,
                            leading: DecoratedBox(
                              decoration: BoxDecoration(
                                color: switch (id) {
                                  'elder-photos' ||
                                  'circle-tab-health' =>
                                    colors.secondaryContainer,
                                  'elder-entertainment' ||
                                  'circle-tab-agenda' =>
                                    colors.tertiaryContainer,
                                  _ => colors.primaryContainer,
                                },
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: ExcludeSemantics(
                                  child: Text(emoji,
                                      textScaler: TextScaler.noScaling,
                                      style: const TextStyle(fontSize: 20)),
                                ),
                              ),
                            ),
                            title: Text(title,
                                style: theme.textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700)),
                            subtitle: Text(hint),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: action,
                          ),
                        ),
                      ),
                  ],
                );
              }),
              if (elder && compact && onMood != null) ...[
                const SizedBox(height: 16),
                _moodCard(context),
              ],
              if (!suiteRole) ...[
                const SizedBox(height: 20),
                CircleOverview(patientId: patientId),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _moodCard(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 16),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Text('¿Cómo te sientes hoy?',
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center),
              const SizedBox(height: 4),
              const Text('Prepara un mensaje para tu familia.',
                  textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (face, label, message) in const [
                    ('😀', 'Bien', 'bien'),
                    ('😐', 'Regular', 'regular'),
                    ('😟', 'Mal', 'mal'),
                  ])
                    ActionChip(
                        label: Text('$face $label'),
                        onPressed: () => onMood!(message)),
                ],
              ),
            ],
          ),
        ),
      );
}
