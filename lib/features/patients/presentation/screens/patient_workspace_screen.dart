import '../../../controls/data/clinical_file_cache.dart';
import 'dart:async';
import '../../../../core/router/section_back_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'elder_games.dart';
import '../../../wearable/wearable_card.dart';
import '../../../news/news_screen.dart';
import 'elder_home.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/section_widgets.dart';
import '../../../../core/domain/enums.dart';
import '../../../../core/diagnostics/usage_events.dart';
import '../../../photos/photos_panel.dart';
import '../../../auth/presentation/providers/session_provider.dart';
import '../../../chat/presentation/chat_panel.dart';
import '../../../chat/presentation/members_panel.dart';
import '../../../routine/presentation/routine_panel.dart';
import '../../../controls/presentation/health_panel.dart';
import '../../../assistant/assistant_screen.dart';
import '../../../settings/more_screen.dart';
import '../../../notifications/notifications_screen.dart';
import '../../../notifications/phone_push_settings.dart';
import '../../../notifications/phone_setup_screen.dart';
import '../../../notifications/help_receiver_settings.dart';
import '../../../notifications/reminder_settings.dart';
import '../../domain/patient_model.dart';
import '../providers/patients_providers.dart';
import 'circle_overview.dart';
import 'circle_sections.dart';
import 'patient_detail_screen.dart';

class PatientWorkspaceScreen extends ConsumerStatefulWidget {
  final String patientId;
  final String? initialSection;
  const PatientWorkspaceScreen({
    super.key,
    required this.patientId,
    this.initialSection,
  });
  @override
  ConsumerState<PatientWorkspaceScreen> createState() =>
      _PatientWorkspaceState();
}

class _PatientWorkspaceState extends ConsumerState<PatientWorkspaceScreen>
    with WidgetsBindingObserver {
  late final ClinicalFileCache _files;
  int _index = 0;
  final _back = SectionBackController();
  final _history = <(int, int, bool)>[];
  bool _leaving = false;
  (int, int, bool) get _location => (
        _index == 3 &&
                ref
                        .read(patientDetailProvider(widget.patientId))
                        .valueOrNull
                        ?.role ==
                    RoleType.doctor
            ? 4
            : _index,
        _healthSection,
        _showDoseList,
      );

  Future<void> _goBack() async {
    if (_leaving) return;
    _leaving = true;
    try {
      if (await _back.handle() || !mounted) return;
      if (!await _canLeave() || !mounted) return;
      if (_history.isNotEmpty) {
        final previous = _history.removeLast();
        setState(() {
          _index = previous.$1;
          _healthSection = previous.$2;
          _showDoseList = previous.$3;
          _hasDraft = false;
          _chatDraft = null;
          _chatTemplate = null;
        });
      } else if (context.canPop()) {
        context.pop();
      } else {
        context.go('/shell?circles=1');
      }
    } finally {
      _leaving = false;
    }
  }

  bool _denied = false, _hasDraft = false;
  String? _chatDraft;
  String? _chatTemplate;
  int _healthSection = 0;
  int _pairingReturnCount = 0;
  bool _showDoseList = false;
  @override
  void initState() {
    super.initState();
    _files = ref.read(clinicalFileCacheProvider);
    _index = switch (widget.initialSection) {
      'chat' => 1,
      'agenda' => 3,
      'health' => 4,
      _ => 0,
    };
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    unawaited(_files.leaveCircle(widget.patientId));
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didUpdateWidget(PatientWorkspaceScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final destination = switch (widget.initialSection) {
      'chat' => 1,
      'agenda' => 3,
      'health' => 4,
      _ => 0,
    };
    if (oldWidget.patientId != widget.patientId) {
      unawaited(_files.leaveCircle(oldWidget.patientId));
      _history.clear();
      _index = destination;
      _healthSection = 0;
      _showDoseList = false;
      _hasDraft = false;
      _chatDraft = null;
      _chatTemplate = null;
      _denied = false;
    } else if (oldWidget.initialSection != widget.initialSection) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _select(destination);
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_denied &&
        _index != 1 &&
        _index != 3 &&
        _index != 4 &&
        _index != 5) {
      ref.invalidate(patientDetailProvider(widget.patientId));
    }
  }

  void _lostAccess() {
    unawaited(_files.leaveCircle(widget.patientId));
    if (!mounted) return;
    setState(() {
      _denied = true;
      _hasDraft = false;
      _chatDraft = null;
    });
    ref.invalidate(myPatientsProvider);
    ref.invalidate(patientDetailProvider(widget.patientId));
  }

  Future<void> _openPairing() async {
    await context.push('/patients/${widget.patientId}/elder-pairing');
    if (mounted) setState(() => _pairingReturnCount++);
  }

  Future<bool> _canLeave() async {
    if (!_hasDraft) return true;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              _index == 1
                  ? 'Tienes un mensaje pendiente'
                  : 'Hay cambios sin guardar',
            ),
            content: Text(
              _index == 1
                  ? 'Puedes volver al chat para continuar o salir y descartar el borrador. Si ya intentaste enviarlo, revisa el chat para comprobar si llegó.'
                  : 'Si sales, se descartarán los cambios que aún estén en este dispositivo.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Seguir aquí'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Salir de todos modos'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _select(
    int next, {
    String? draft,
    String? template,
    int healthSection = 0,
    bool showDoseList = false,
  }) async {
    final target = (next, healthSection, showDoseList);
    if (target == _location || _leaving) return;
    if (ref.read(patientDetailProvider(widget.patientId)).valueOrNull?.role ==
            RoleType.doctor &&
        (next == 3 || next == 5)) {
      return;
    }
    if (next == 8) {
      await context.push('/marketplace');
      return;
    }
    if (!await _canLeave() || !mounted) return;
    setState(() {
      _history.remove(target);
      _history.remove(_location);
      _history.add(_location);
      if (_history.length > 32) _history.removeAt(0);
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
              Text(
                'Cambiar de círculo',
                style: Theme.of(sheet).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              for (final circle in circles)
                Card(
                  child: ListTile(
                    title: Text(circle.fullName),
                    leading: const CircleAvatar(
                      child: Icon(Icons.person_outline),
                    ),
                    subtitle: Text(
                      circle.id == widget.patientId
                          ? 'Círculo activo'
                          : 'Círculo de cuidado',
                    ),
                    trailing: Icon(
                      circle.id == widget.patientId
                          ? Icons.check
                          : Icons.chevron_right,
                    ),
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

  /// Una sola fila que se desplaza: nunca roba alto a los mensajes ni se parte.
  Widget _communicationTabs(int active) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        child: Row(
          children: [
            ChoiceChip(
              key: const Key('communication-chat'),
              avatar: const Icon(Icons.chat_bubble_outline, size: 18),
              label: const Text('Mensajes'),
              selected: active == 1,
              showCheckmark: false,
              onSelected: (_) => _select(1),
            ),
            const SizedBox(width: 8),
            ChoiceChip(
              key: const Key('communication-photos'),
              avatar: const Icon(Icons.photo_outlined, size: 18),
              label: const Text('Recuerdos'),
              selected: active == 5,
              showCheckmark: false,
              onSelected: (_) => _select(5),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final patient = ref.watch(patientDetailProvider(widget.patientId));
    final sessionUser = ref.watch(sessionProvider).valueOrNull;
    final userId = sessionUser?.id;
    final circles =
        ref.watch(myPatientsProvider).valueOrNull ?? const <PatientModel>[];
    final membership =
        circles.where((p) => p.id == widget.patientId).firstOrNull;
    final memberRole = patient.valueOrNull?.role ?? membership?.role;
    final elder = memberRole == RoleType.elder;
    ref.listen(patientDetailProvider(widget.patientId), (before, after) {
      final previous = before?.valueOrNull?.role;
      final next = after.valueOrNull?.role;
      if (previous != null && next != null && previous != next) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            setState(() {
              _history.clear();
              _index = 0;
              _hasDraft = false;
              _chatDraft = null;
            });
          }
        });
      }
    });
    final displayIndex = memberRole == RoleType.doctor && _index == 3
        ? 4
        : !elder && (_index == 10 || _index == 11)
            ? 0
            : _index;
    final profile = ref.watch(sessionProvider).valueOrNull?.profile;
    final family = memberRole == RoleType.family;
    final caregiver = memberRole == RoleType.caregiver;
    final wireframeTabs = family || caregiver;
    final navigationTabs = wireframeTabs
        ? [0, caregiver ? 9 : 4, 1, 8, 6]
        : elder
            ? const [0, 1, 5, 10, 11, 6]
            : const [0, 2, 1, 4, 6];
    final tab = navigationTabs.indexOf(
      caregiver && displayIndex == 4
          ? 9
          : wireframeTabs && displayIndex == 5
              ? 1
              : displayIndex,
    );

    final available =
        !_denied && patient.hasValue && !patient.hasError && !patient.isLoading;
    final viewport = MediaQuery.sizeOf(context);
    final compactTitle =
        viewport.width < 480 && MediaQuery.textScalerOf(context).scale(22) > 30;
    final sectionTitle = switch (displayIndex) {
      1 => elder ? 'Familia' : 'Chat',
      2 => 'Mi círculo',
      3 => 'Agenda',
      4 => 'Salud',
      5 => 'Fotos',
      6 => 'Más',
      7 => compactTitle ? 'Ficha' : 'Ficha de cuidado',
      10 => 'Juegos',
      11 => 'Alegrías',
      _ => 'Inicio',
    };
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final hideChatNavigation = displayIndex == 1 && keyboardOpen;
    final sectionTone = switch (displayIndex) {
      1 => SectionTone.chat,
      3 => SectionTone.agenda,
      4 || 9 => SectionTone.health,
      5 => SectionTone.photos,
      10 => SectionTone.joy,
      11 => SectionTone.news,
      _ => SectionTone.circle,
    };
    final background = sectionTone.background(context);
    final sectionIcon = switch (sectionTone) {
      SectionTone.chat => Icons.chat_outlined,
      SectionTone.agenda => Icons.calendar_month_outlined,
      SectionTone.health => Icons.medical_services_outlined,
      SectionTone.photos => Icons.photo_library_outlined,
      SectionTone.joy => Icons.sports_esports_outlined,
      SectionTone.news => Icons.newspaper_outlined,
      _ => Icons.groups_outlined,
    };
    final notices =
        available && family ? ref.watch(noticesFeedProvider).valueOrNull : null;
    final unread = notices?['unread'];
    final compactLandscape =
        viewport.width > viewport.height && viewport.height < 480;
    final showAssistant =
        available && !_hasDraft && displayIndex != 6 && !keyboardOpen;
    const assistantTooltip = 'Consultar el asistente de este círculo';
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _goBack();
      },
      child: Scaffold(
        backgroundColor: background,
        appBar: AppBar(
          leading: IconButton(
              tooltip: 'Volver',
              icon: const Icon(Icons.arrow_back),
              onPressed: _goBack),
          backgroundColor: background,
          title: available && wireframeTabs
              ? InkWell(
                  onTap: () => _pickCircle(circles),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        if (viewport.width >= 420)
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
                        if (viewport.width >= 420) const SizedBox(width: 8),
                        Flexible(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                patient.requireValue.fullName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              if (MediaQuery.textScalerOf(context).scale(12) <=
                                  17)
                                Text(
                                  'Cambiar de círculo',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                        const Icon(Icons.expand_more, size: 18),
                      ],
                    ),
                  ),
                )
              : SectionHeading(
                  title: available
                      ? (compactTitle || viewport.width < 600
                          ? sectionTitle
                          : 'AgeCare · $sectionTitle')
                      : 'Círculo de cuidado',
                  icon: sectionIcon,
                  tone: sectionTone,
                  compact: true,
                  singleLine: true,
                ),
          actions: [
            if (showAssistant)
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
                  label: Text(
                    unread is int && unread > 99 ? '99+' : '${unread ?? 0}',
                  ),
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
              },
            ),
          ],
        ),
        bottomNavigationBar: available && !hideChatNavigation
            ? _WorkspaceNavigation(
                compactLandscape: compactLandscape,
                selectedIndex: tab < 0 ? 0 : tab,
                onDestinationSelected: (position) =>
                    _select(navigationTabs[position]),
                destinations: [
                  NavigationDestination(
                    key: const Key('circle-tab-record'),
                    icon: const _NavEmoji('🏡'),
                    label: wireframeTabs ? 'Hoy' : 'Inicio',
                  ),
                  if (wireframeTabs)
                    NavigationDestination(
                      key: Key(
                        caregiver ? 'circle-tab-register' : 'circle-tab-health',
                      ),
                      icon: const _NavEmoji('💙'),
                      label: caregiver ? 'Registrar' : 'Salud',
                    )
                  else if (elder)
                    const NavigationDestination(
                      key: Key('circle-tab-chat'),
                      icon: _NavEmoji('💬'),
                      label: 'Familia',
                    )
                  else
                    const NavigationDestination(
                      key: Key('circle-tab-members'),
                      icon: _NavEmoji('👥'),
                      label: 'Círculo',
                    ),
                  if (elder)
                    const NavigationDestination(
                      key: Key('circle-tab-photos'),
                      icon: _NavEmoji('🖼️'),
                      label: 'Fotos',
                    )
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
                                  : 'Chat',
                    ),
                  if (wireframeTabs)
                    NavigationDestination(
                      key: const Key('circle-tab-caregivers'),
                      icon: _NavEmoji(caregiver ? '💼' : '🤝'),
                      label: caregiver
                          ? 'Trabajo'
                          : viewport.width >= 420
                              ? 'Cuidadoras'
                              : 'Apoyo',
                    )
                  else if (elder)
                    const NavigationDestination(
                      key: Key('circle-tab-games'),
                      icon: _NavEmoji('🎲'),
                      label: 'Juegos',
                    )
                  else
                    const NavigationDestination(
                      key: Key('circle-tab-health'),
                      icon: _NavEmoji('💙'),
                      label: 'Salud',
                    ),
                  if (elder)
                    const NavigationDestination(
                      key: Key('circle-tab-news'),
                      icon: _NavEmoji('📰'),
                      label: 'Alegrías',
                    ),
                  const NavigationDestination(
                    key: Key('circle-tab-more'),
                    icon: _NavEmoji('⚙️'),
                    label: 'Más',
                  ),
                ],
              )
            : null,
        body: _denied
            ? _blocked('Este círculo ya no está disponible para tu cuenta.')
            : patient.when(
                skipLoadingOnRefresh: false,
                skipLoadingOnReload: false,
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => _blocked(
                  e is ApiException
                      ? e.message
                      : 'No pudimos comprobar el acceso a esta ficha.',
                ),
                data: (_) => SectionBackScope(
                    controller: _back,
                    child: KeyedSubtree(
                      key: ValueKey(
                        '$userId:${widget.patientId}:${patient.valueOrNull?.role}:$displayIndex:${displayIndex == 4 ? '$_healthSection:$_showDoseList' : ''}',
                      ),
                      child: switch (displayIndex) {
                        1 => ChatPanel(
                            patientId: widget.patientId,
                            elder: elder,
                            sectionSwitch: wireframeTabs && !keyboardOpen
                                ? _communicationTabs(1)
                                : null,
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
                            },
                          ),
                        2 => MembersPanel(
                            key: ValueKey(_pairingReturnCount),
                            patientId: widget.patientId,
                            onAccessLost: _lostAccess,
                            actions: [
                              if (membership?.role == RoleType.family &&
                                  membership?.isOwner == true)
                                OutlinedButton(
                                  onPressed: () => showDialog<void>(
                                      context: context,
                                      builder: (_) => HelpReceiverSettings(
                                          patient: widget.patientId)),
                                  child:
                                      const Text('Pedidos de ayuda al médico'),
                                ),
                              if (sessionUser?.profile == RoleType.family &&
                                  membership?.role == RoleType.family &&
                                  membership?.isOwner == true)
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 4, 16, 8),
                                  child: SizedBox(
                                    width: double.infinity,
                                    child: FilledButton.tonalIcon(
                                      onPressed: _openPairing,
                                      style: FilledButton.styleFrom(
                                        minimumSize: const Size(64, 64),
                                        backgroundColor:
                                            SectionTone.health.tint(context),
                                        foregroundColor: Theme.of(context)
                                            .colorScheme
                                            .onSurface,
                                        textStyle: Theme.of(context)
                                            .textTheme
                                            .titleMedium
                                            ?.copyWith(
                                              fontSize: 20,
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                      icon: const Icon(Icons.qr_code_scanner),
                                      label: const Text(
                                          'Conectar al adulto mayor con un QR'),
                                    ),
                                  ),
                                ),
                              if (elder)
                                Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: FilledButton.tonalIcon(
                                    onPressed: () => _select(1),
                                    icon: const Icon(Icons.chat_bubble_outline),
                                    label: const Text('Escribir a mi familia'),
                                  ),
                                ),
                              if (membership?.isOwner == true)
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 4, 16, 8),
                                  child: Card(
                                      child: ListTile(
                                    leading: const Icon(Icons.badge_outlined),
                                    title: const Text(
                                      'Datos de la persona e invitaciones',
                                    ),
                                    subtitle: const Text(
                                      'El círculo reúne al equipo. La ficha identifica a la persona cuidada.',
                                    ),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: () => _select(7),
                                  )),
                                ),
                            ],
                          ),
                        3 => RoutinePanel(
                            patientId: widget.patientId,
                            medicationReminders: memberRole == RoleType.elder
                                ? null
                                : memberRole == RoleType.caregiver,
                            onAccessLost: _lostAccess,
                            onDraftChanged: (value) {
                              if (mounted && _hasDraft != value) {
                                setState(() => _hasDraft = value);
                              }
                            },
                          ),
                        5 => Column(
                            children: [
                              if (wireframeTabs) _communicationTabs(5),
                              Expanded(
                                child: PhotosPanel(
                                  patientId: widget.patientId,
                                  onAccessLost: _lostAccess,
                                  onDraftChanged: (v) {
                                    if (mounted && _hasDraft != v) {
                                      setState(() => _hasDraft = v);
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                        4 => HealthPanel(
                            patientId: widget.patientId,
                            role: memberRole,
                            medicationReminders: memberRole == RoleType.elder
                                ? null
                                : memberRole == RoleType.caregiver,
                            initialSection: _healthSection,
                            onNavigate: (section, doses) => _select(4,
                                healthSection: section, showDoseList: doses),
                            showDoseList: _showDoseList,
                            onAccessLost: _lostAccess,
                            onDraftChanged: (value) {
                              if (mounted && _hasDraft != value) {
                                setState(() => _hasDraft = value);
                              }
                            },
                          ),
                        6 => MoreScreen(
                            embedded: true,
                            onCircle: () => _select(2),
                            onAgenda: memberRole == RoleType.doctor
                                ? null
                                : () => _select(3),
                          ),
                        7 => PatientDetailScreen(
                            patientId: widget.patientId,
                            embedded: true,
                            onDraftChanged: (value) {
                              if (mounted) setState(() => _hasDraft = value);
                            },
                          ),
                        9 => UsageScreen(
                            // provisional: confirmar con la consola si checkin = abrir o completar.
                            feature: UsageFeature.checkin,
                            child: CaregiverRegister(
                              onMedication: () => _select(4,
                                  healthSection: 2, showDoseList: true),
                              onControls: () => _select(4),
                              onPhoto: () => _select(5),
                              onMessage: (value) => _select(1, template: value),
                            ),
                          ),
                        10 => const UsageScreen(
                            feature: UsageFeature.entertainment,
                            child: ElderGames()),
                        11 => const NewsScreen(),
                        _ => UsageScreen(
                            feature: UsageFeature.homeTrafficLight,
                            child: CircleHome(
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
                              manageWearable:
                                  membership?.role == RoleType.elder,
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
                              onMood: (value) => _select(1, draft: value),
                            ),
                          ),
                      },
                    )),
              ),
      ),
    );
  }

  Widget _blocked(String message) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () {
                  ref.invalidate(myPatientsProvider);
                  context.go('/shell?circles=1');
                },
                child: const Text('Volver y actualizar círculos'),
              ),
            ],
          ),
        ),
      );
}

class _WorkspaceNavigation extends StatelessWidget {
  const _WorkspaceNavigation({
    required this.compactLandscape,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
  });

  final bool compactLandscape;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<NavigationDestination> destinations;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, bounds) {
          final theme = Theme.of(context);
          final barTheme = NavigationBarTheme.of(context);
          final labelStyles = [
            for (final states in [
              const <WidgetState>{},
              {WidgetState.selected}
            ])
              barTheme.labelTextStyle?.resolve(states) ??
                  theme.textTheme.labelMedium,
          ];
          final direction = Directionality.of(context);
          final labelWidth = bounds.maxWidth / destinations.length -
              (barTheme.labelPadding?.resolve(direction).horizontal ?? 0);
          final scaler = MediaQuery.textScalerOf(context);
          final painter = TextPainter(textDirection: direction, maxLines: 1);

          bool labelsFitAt(TextScaler candidate) {
            painter.textScaler = candidate;
            return destinations
                .every((destination) => labelStyles.every((style) {
                      painter.text =
                          TextSpan(text: destination.label, style: style);
                      painter.layout();
                      return painter.width <= labelWidth;
                    }));
          }

          final labelsFit = labelsFitAt(TextScaler.noScaling);
          const maxScale = 1.3;
          var labelScale = maxScale;
          if (labelsFit &&
              !labelsFitAt(scaler.clamp(maxScaleFactor: maxScale))) {
            var lower = 1.0;
            var upper = maxScale;
            // Busca la mayor escala que cabe con la fuente efectiva de la barra.
            for (var step = 0; step < 8; step++) {
              final middle = (lower + upper) / 2;
              if (labelsFitAt(scaler.clamp(maxScaleFactor: middle))) {
                lower = middle;
              } else {
                upper = middle;
              }
            }
            labelScale = lower;
          }
          painter.dispose();
          return MediaQuery.withClampedTextScaling(
            maxScaleFactor: labelScale,
            child: SectionSurface(
              tone: SectionTone.circle,
              padding: EdgeInsets.zero,
              radius: const BorderRadius.vertical(top: Radius.circular(20)),
              blurFixedChrome: true,
              child: NavigationBar(
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                height: compactLandscape ? 62 : (labelsFit ? 80 : 64),
                labelBehavior: labelsFit
                    ? NavigationDestinationLabelBehavior.alwaysShow
                    : NavigationDestinationLabelBehavior.alwaysHide,
                selectedIndex: selectedIndex,
                onDestinationSelected: onDestinationSelected,
                destinations: destinations,
              ),
            ),
          );
        },
      );
}

class _NavEmoji extends StatelessWidget {
  const _NavEmoji(this.symbol);
  final String symbol;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Text(
          symbol,
          textScaler: TextScaler.noScaling,
          style: const TextStyle(
              fontSize: 21,
              height: 1.1,
              fontFamilyFallback: ['Segoe UI Emoji']),
        ),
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
  final bool manageWearable;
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
    this.manageWearable = false,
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
    if (elder) {
      return ElderHome(
        name: name,
        patientId: patientId,
        reminders: ReminderSettings(patientId, medicationReminders: null),
        phonePush: const PhonePushSettings(onlyPrompt: true),
        onSelect: onSelect,
        onDraft: onMood,
        overview: CircleOverview(patientId: patientId),
        wearable: manageWearable
            ? WearableCard(key: ValueKey(patientId), patientId: patientId)
            : null,
      );
    }

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final suiteRole = family || caregiver;
    final actions = [
      (
        '💬',
        'Chat del círculo',
        'Mensajes y novedades',
        'home-chat',
        () => onSelect(1),
      ),
      if (suiteRole)
        (
          '📅',
          'Agenda de cuidado',
          'Horarios y actividades',
          suiteRole ? 'circle-tab-agenda' : 'home-agenda',
          () => onSelect(3),
        ),
      if (!family)
        (
          '💙',
          'Salud y cuidados',
          'Medicamentos y controles',
          suiteRole ? 'circle-tab-health' : 'home-health',
          () => onSelect(4),
        ),
      if (showCaregivers)
        (
          '🤝',
          'Cuidadoras y cuidadores',
          'Buscar apoyo y ver mis consultas',
          'home-caregivers',
          () => context.push('/marketplace'),
        ),
      (
        '👥',
        'Mi círculo',
        'Personas que acompañan',
        suiteRole ? 'circle-tab-members' : 'home-circle',
        () => onSelect(2),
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
              const SectionHeading(
                  title: 'Hoy',
                  icon: Icons.home_outlined,
                  tone: SectionTone.circle,
                  compact: true),
              if (!compact)
                Text(
                  MaterialLocalizations.of(context)
                      .formatFullDate(DateTime.now()),
                  style: theme.textTheme.bodyMedium,
                ),
              const SizedBox(height: 12),
              if (suiteRole) ...[
                PhoneNoticeSummary(patient: patientId, circleName: name),
                const PhonePushSettings(onlyPrompt: true),
              ],
              if (family) ...[
                Card(
                  color: unread > 0 ? colors.tertiaryContainer : null,
                  child: ListTile(
                    leading: const Icon(Icons.notifications_outlined),
                    title: Text(
                      unread > 0
                          ? 'Avisos sin leer: $unread'
                          : 'Avisos de tu cuenta',
                    ),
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
                    leading: CircleAvatar(
                      backgroundColor: colors.surface,
                      child: Icon(Icons.favorite_rounded,
                          color: AppColors.heartFor(theme.brightness)),
                    ),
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
              LayoutBuilder(
                builder: (context, box) {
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
                                  // Cada acceso con su matiz, siempre junto al
                                  // emoji y al texto que lo nombran.
                                  color: switch (id) {
                                    'circle-tab-health' ||
                                    'home-health' =>
                                      SectionTone.health.tint(context),
                                    'circle-tab-agenda' ||
                                    'home-agenda' =>
                                      SectionTone.agenda.tint(context),
                                    'home-caregivers' =>
                                      SectionTone.photos.tint(context),
                                    'circle-tab-members' ||
                                    'home-circle' =>
                                      SectionTone.circle.tint(context),
                                    _ => SectionTone.chat.tint(context),
                                  },
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: ExcludeSemantics(
                                    child: Text(
                                      emoji,
                                      textScaler: TextScaler.noScaling,
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontFamilyFallback: ['Segoe UI Emoji'],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              title: Text(
                                title,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(hint),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: action,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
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
}
