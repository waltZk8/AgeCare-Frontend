import '../console/console_catalog.dart';
import '../../core/theme/action_feedback_layout.dart';
import '../../core/diagnostics/usage_events.dart';
import '../moderation/report_action.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import '../../core/theme/section_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/domain/enums.dart';
import '../auth/presentation/providers/session_provider.dart';
import 'market_controller.dart';
import 'caregiver_plan_screen.dart';
import 'professional_photo.dart';
import 'market_visuals.dart';

String marketStatus(Object? status) => switch (status) {
      'pending' => 'Pendiente',
      'responded' => 'Respondida',
      'accepted' => 'Aceptada',
      'discarded' => 'Cerrada',
      _ => 'Sin estado disponible',
    };

class MarketScreen extends ConsumerWidget {
  const MarketScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).valueOrNull;
    if (user == null ||
        ![RoleType.family, RoleType.caregiver].contains(user.profile)) {
      return const Scaffold(
          body: Center(
              child: Text(
                  'Este apartado está disponible para Familiar y Cuidador.')));
    }
    return UsageScreen(
        feature: UsageFeature.marketplace,
        child: _MarketContent(
            key: ValueKey(user.id),
            repository: ref.watch(marketRepositoryProvider),
            caregiver: user.profile == RoleType.caregiver));
  }
}

class _MarketContent extends StatefulWidget {
  final MarketRepository repository;
  final bool caregiver;
  const _MarketContent(
      {super.key, required this.repository, required this.caregiver});
  @override
  State<_MarketContent> createState() => _MarketState();
}

class _MarketState extends State<_MarketContent> with WidgetsBindingObserver {
  late final MarketController c;
  final _search = TextEditingController(), _message = TextEditingController();
  final _contentScroll = ScrollController();
  bool _dirty = false;
  bool _articles = false;
  bool _editingAvatar = false;
  int _avatarRevision = 0;
  String? _listingId;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    c = MarketController(widget.repository, caregiver: widget.caregiver)
      ..addListener(_changed);
    c.load();
  }

  void _changed() {
    if (mounted) {
      if (c.denied) {
        _message.clear();
        _dirty = false;
        _listingId = null;
      }
      setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    c.removeListener(_changed);
    c.dispose();
    _search.dispose();
    _message.dispose();
    _contentScroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_dirty &&
        !_editingAvatar &&
        c.pending == null &&
        !c.busy &&
        c.view != MarketView.compose &&
        !_articles) {
      c.load(requestedPage: c.page);
    }
  }

  Future<bool> _leaveDraft({bool allowLoading = false}) async {
    if (c.saving || (c.loading && !allowLoading) || _editingAvatar) {
      return false;
    }
    if (!_dirty && c.pending == null) return true;
    final leave = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Hay un mensaje o cambios sin confirmar'),
                content: const Text(
                    'Si un envío no recibió respuesta, puede haberse guardado. Puedes reintentar el mismo mensaje o revisar la conversación antes de escribirlo otra vez.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Seguir aquí')),
                  TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Descartar y continuar'))
                ]));
    if (leave == true && mounted) {
      c.discardPending();
      _message.clear();
      setState(() => _dirty = false);
      return true;
    }
    return false;
  }

  Future<void> _view(MarketView view, {int page = 1, String? search}) async {
    if (await _leaveDraft() && mounted) {
      setState(() => _listingId = null);
      await c.load(target: view, requestedPage: page, search: search);
    }
  }

  bool get _inConversation =>
      c.view == MarketView.conversation || c.view == MarketView.compose;

  Future<void> _back() async {
    if (_articles) {
      setState(() => _articles = false);
      return;
    }
    if (!await _leaveDraft() || !mounted) return;
    if (_listingId != null) {
      setState(() => _listingId = null);
    } else if (_inConversation) {
      await c.load(target: MarketView.inbox);
    } else {
      final router = GoRouter.maybeOf(context);
      if (router == null) {
        await Navigator.of(context).maybePop();
      } else if (router.canPop()) {
        router.pop();
      } else {
        router.go('/shell');
      }
    }
  }

  Future<void> _send() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (await c.send(_message.text) && mounted) {
      _message.clear();
      setState(() => _dirty = false);
      _showNewestMessage();
    }
  }

  Future<void> _openInquiry(String id) async {
    await c.openInquiry(id);
    if (mounted) _showNewestMessage();
  }

  void _showNewestMessage() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_contentScroll.hasClients ||
          c.view != MarketView.conversation ||
          c.page != 1) {
        return;
      }
      _contentScroll.jumpTo(_contentScroll.position.maxScrollExtent);
    });
  }

  Future<void> _state(String state) async {
    if (!await _leaveDraft() || !mounted) return;
    final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: Text(state == 'accepted'
                    ? 'Aceptar esta consulta'
                    : state == 'pending'
                        ? 'Reabrir la consulta'
                        : 'Cerrar la consulta'),
                content: const Text(
                    'Este cambio solo organiza la consulta. No contrata servicios ni añade a nadie al círculo de cuidado. Los permisos se conceden mediante una invitación independiente.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancelar')),
                  ElevatedButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Confirmar'))
                ]));
    if (confirm == true && mounted) {
      await c.changeState(state);
    }
  }

  Future<void> _openReviews(String id) async {
    if (!await _leaveDraft() || !mounted) return;
    await context.push<void>('/marketplace/caregivers/$id/reviews');
    if (mounted) await c.load(requestedPage: c.page);
  }

  Map<String, dynamic>? get _selectedListing =>
      c.items.where((item) => item['caregiver_id'] == _listingId).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final selected =
        c.view == MarketView.catalog && !c.denied ? _selectedListing : null;
    final showCards = !c.loading &&
        !c.denied &&
        c.view == MarketView.catalog &&
        selected == null;
    final compactHeader = MediaQuery.sizeOf(context).width < 480 &&
        MediaQuery.textScalerOf(context).scale(16) > 24;
    return PopScope(
      canPop: !_articles &&
          !_inConversation &&
          !_dirty &&
          !_editingAvatar &&
          c.pending == null &&
          !c.saving &&
          _listingId == null,
      onPopInvokedWithResult: (popped, result) async {
        if (!popped) {
          await _back();
        }
      },
      child: Scaffold(
        backgroundColor: SectionTone.caregivers.background(context),
        bottomNavigationBar: !_articles && selected != null
            ? SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
                  child: FilledButton(
                    key: Key('contact-${selected['caregiver_id']}'),
                    style:
                        FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                    onPressed:
                        c.busy || c.stale ? null : () => _contact(selected),
                    child: Text(selected['existing_inquiry'] == null
                        ? 'Enviar consulta'
                        : 'Ver conversación'),
                  ),
                ))
            : null,
        appBar: AppBar(
            backgroundColor: SectionTone.caregivers.background(context),
            titleSpacing: compactHeader ? 8 : null,
            title: compactHeader && _listingId == null
                ? Text('Marketplace',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: SectionTone.caregivers.accent(context),
                          fontWeight: FontWeight.w800,
                        ))
                : SectionHeading(
                    title: _listingId == null
                        ? 'Marketplace'
                        : compactHeader
                            ? 'Perfil'
                            : 'Perfil de servicios',
                    icon: Icons.volunteer_activism_outlined,
                    tone: SectionTone.caregivers,
                    compact: true,
                    singleLine: true,
                  ),
            leading: IconButton(
                tooltip: 'Volver',
                onPressed: _back,
                icon: const Icon(Icons.arrow_back)),
            actions: [
              if (_listingId == null && !_articles)
                IconButton(
                    tooltip: 'Actualizar consultas',
                    onPressed: c.busy || c.view == MarketView.compose
                        ? null
                        : () => _view(c.view, page: c.page),
                    icon: const Icon(Icons.refresh))
            ]),
        body: _withSectionSwitcher(_articles
            ? const ProductsScreen(embedded: true)
            : _withComposer(SafeArea(
                child: Center(
                    child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ActionFeedbackLayout(
                  message: c.error,
                  detail: c.feedback,
                  body: CustomScrollView(
                      controller: _contentScroll,
                      key: PageStorageKey((c.view, _listingId)),
                      slivers: [
                        SliverPadding(
                            padding: const EdgeInsets.all(20),
                            sliver: SliverMainAxisGroup(slivers: [
                              SliverList.list(children: [
                                if (_listingId == null) ...[
                                  const Text(
                                      'Perfiles autodeclarados. AgeCare no acredita credenciales ni garantiza disponibilidad.'),
                                  const SizedBox(height: 12),
                                  Wrap(spacing: 8, runSpacing: 8, children: [
                                    OutlinedButton(
                                        style: _tabStyle(c.view ==
                                            (widget.caregiver
                                                ? MarketView.profile
                                                : MarketView.catalog)),
                                        onPressed: c.busy
                                            ? null
                                            : () => _view(widget.caregiver
                                                ? MarketView.profile
                                                : MarketView.catalog),
                                        child: Text(widget.caregiver
                                            ? 'Mi perfil de servicios'
                                            : 'Buscar cuidadores')),
                                    OutlinedButton(
                                        key: const Key('market-inbox'),
                                        style: _tabStyle(
                                            c.view == MarketView.inbox),
                                        onPressed: c.busy
                                            ? null
                                            : () => _view(MarketView.inbox),
                                        child: const Text('Mis consultas')),
                                  ]),
                                  const SizedBox(height: 16),
                                ],
                                if (c.loading) const LinearProgressIndicator(),
                                if (c.loading &&
                                    c.view == MarketView.catalog &&
                                    c.data == null)
                                  const MarketSkeletons(),
                                if (!c.loading && !c.denied) ...[
                                  if (selected != null)
                                    _listingDetails(selected),
                                  if (showCards) ..._catalog(),
                                ],
                              ]),
                              if (showCards)
                                SliverList.builder(
                                  itemCount: c.items.length,
                                  itemBuilder: (_, index) =>
                                      _catalogCard(c.items[index]),
                                ),
                              SliverList.list(children: [
                                if (!c.loading && !c.denied) ...[
                                  if (c.view == MarketView.inbox) ..._inbox(),
                                  if (widget.caregiver)
                                    OutlinedButton(
                                        onPressed: () async {
                                          if (await _leaveDraft() &&
                                              context.mounted) {
                                            await Navigator.of(context).push(
                                                MaterialPageRoute<void>(
                                                    builder: (_) =>
                                                        const CaregiverPlanScreen()));
                                          }
                                        },
                                        child:
                                            const Text('Mi plan de cuidadora')),
                                  if (c.view == MarketView.profile &&
                                      c.data != null) ...[
                                    if (!c.stale)
                                      ProfessionalAvatar(
                                        repository: widget.repository,
                                        path: '/profile/assets/avatar',
                                        name: c.data?['profile']
                                                ?['display_name'] as String? ??
                                            '',
                                        editable: true,
                                        onEditing: (value) => setState(() {
                                          _editingAvatar = value;
                                          if (!value) _avatarRevision++;
                                        }),
                                      ),
                                    const Divider(height: 36),
                                    if (reviewStatusMessage(c.data?['profile']
                                            ?['review_status'] as String?)
                                        case final message?)
                                      Card(
                                          child: Padding(
                                              padding: const EdgeInsets.all(16),
                                              child: Text(message))),
                                    MarketProfileForm(
                                        key: ValueKey(
                                            'profile-${c.data?['profile']?['version'] ?? 0}'),
                                        initial: Map<String, dynamic>.from(
                                            c.data?['profile'] as Map? ?? {}),
                                        busy:
                                            c.busy || c.stale || _editingAvatar,
                                        repository:
                                            c.stale ? null : widget.repository,
                                        avatarRevision: _avatarRevision,
                                        onDirty: () {
                                          if (!_dirty) {
                                            setState(() => _dirty = true);
                                          }
                                        },
                                        onSave: (data) async {
                                          if (await c.saveProfile(data) &&
                                              mounted) {
                                            setState(() => _dirty = false);
                                          }
                                        }),
                                    if (c.data?['profile']?['caregiver_id']
                                        case final String id)
                                      TextButton(
                                          onPressed: c.busy
                                              ? null
                                              : () => _openReviews(id),
                                          child: const Text('Ver mis reseñas')),
                                  ],
                                  if ([
                                    MarketView.conversation,
                                    MarketView.compose
                                  ].contains(c.view))
                                    ..._conversation(),
                                  if (_listingId == null &&
                                      (c.data?['has_more'] == true ||
                                          c.page > 1))
                                    Wrap(
                                        spacing: 12,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          TextButton(
                                              onPressed: c.busy || c.page == 1
                                                  ? null
                                                  : () => _view(c.view,
                                                      page: c.page - 1),
                                              child: const Text(
                                                  'Página anterior')),
                                          Text('Página ${c.page}'),
                                          TextButton(
                                              onPressed: c.busy ||
                                                      c.data?['has_more'] !=
                                                          true
                                                  ? null
                                                  : () => _view(c.view,
                                                      page: c.page + 1),
                                              child: const Text(
                                                  'Página siguiente')),
                                        ]),
                                ],
                                if (c.error != null && !c.busy && !c.denied)
                                  OutlinedButton(
                                      onPressed: () =>
                                          _view(c.view, page: c.page),
                                      child: const Text('Reintentar consulta')),
                              ]),
                            ])),
                      ]),
                ),
              ))))),
      ),
    );
  }

  Widget _withComposer(Widget body) {
    if (!_inConversation || c.closed || c.denied) return body;
    // Scaffold already subtracts the keyboard from these body constraints.
    return LayoutBuilder(builder: (context, bounds) {
      return Column(children: [
        Expanded(child: body),
        SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 720,
                maxHeight: bounds.maxHeight,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Flexible(
                      child: SingleChildScrollView(
                        primary: false,
                        child: TextField(
                          key: const Key('market-message'),
                          controller: _message,
                          enabled: !c.busy && !c.stale && c.pending == null,
                          minLines: 1,
                          maxLines: 3,
                          maxLength: 2000,
                          onChanged: (text) {
                            final dirty = text.isNotEmpty;
                            if (_dirty != dirty) {
                              setState(() => _dirty = dirty);
                            }
                          },
                          decoration:
                              const InputDecoration(labelText: 'Tu mensaje'),
                        ),
                      ),
                    ),
                    ElevatedButton(
                      key: const Key('market-send'),
                      onPressed: c.busy || c.stale ? null : _send,
                      child: Text(c.pending == null
                          ? 'Enviar mensaje'
                          : 'Reintentar el mismo envío'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ]);
    });
  }

  Widget _withSectionSwitcher(Widget body) {
    if (widget.caregiver || _listingId != null || _inConversation) return body;
    return Column(children: [
      SafeArea(
          top: false,
          bottom: false,
          child: Row(children: [
            for (final (articles, title) in const [
              (false, 'Cuidadoras'),
              (true, 'Artículos'),
            ])
              Expanded(
                child: Semantics(
                  selected: _articles == articles,
                  child: TextButton(
                    style: _tabStyle(_articles == articles),
                    onPressed: () async {
                      if (_articles != articles &&
                          await _leaveDraft(allowLoading: true) &&
                          mounted) {
                        setState(() => _articles = articles);
                      }
                    },
                    child: Text(title, textAlign: TextAlign.center),
                  ),
                ),
              ),
          ])),
      Expanded(child: body),
    ]);
  }

  void _showProfile(Map<String, dynamic> item) {
    setState(() => _listingId = item['caregiver_id'] as String);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _contentScroll.hasClients) {
        _contentScroll.jumpTo(0);
      }
    });
  }

  void _contact(Map<String, dynamic> item) {
    if (c.busy || c.stale) return;
    _message.clear();
    _dirty = false;
    _listingId = null;
    final prior = item['existing_inquiry'] as Map?;
    if (prior != null) {
      unawaited(_openInquiry(prior['inquiry_id'] as String));
    } else {
      c.compose(item['caregiver_id'] as String);
    }
  }

  ButtonStyle _tabStyle(bool selected) {
    final accent = SectionTone.caregivers.accent(context);
    return OutlinedButton.styleFrom(
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      backgroundColor: selected ? accent : null,
      foregroundColor:
          selected ? SectionTone.readableOn(Colors.white, accent) : accent,
      side: BorderSide(color: accent),
    );
  }

  List<Widget> _catalog() {
    return [
      const SectionHeading(
          title: 'Encuentra apoyo para tu familia',
          icon: Icons.search,
          tone: SectionTone.caregivers),
      const SizedBox(height: 16),
      TextField(
          key: const Key('market-search'),
          controller: _search,
          maxLength: 80,
          decoration: const InputDecoration(
              labelText: 'Buscar',
              helperText: 'Comuna o servicio',
              helperMaxLines: 2,
              counterText: '',
              prefixIcon: Icon(Icons.search)),
          onSubmitted: (q) => _view(MarketView.catalog, search: q.trim())),
      const SizedBox(height: 12),
      ElevatedButton(
          onPressed: c.busy
              ? null
              : () => _view(MarketView.catalog, search: _search.text.trim()),
          child: const Text('Buscar')),
      const SizedBox(height: 12),
      if (c.error == null && c.data != null && c.items.isEmpty)
        Card(
            child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(children: [
                  const Icon(Icons.people_outline, size: 48),
                  const SizedBox(height: 12),
                  Text('Aún no encontramos perfiles',
                      style: Theme.of(context).textTheme.titleLarge),
                  const Text(
                      'Solo ves perfiles publicados y autorizados para tu cuenta. Prueba otra comuna o servicio, o vuelve a consultar más tarde.'),
                  TextButton(
                      onPressed: () {
                        _search.clear();
                        _view(MarketView.catalog, search: '');
                      },
                      child: const Text('Limpiar búsqueda')),
                ]))),
    ];
  }

  Widget _catalogCard(Map<String, dynamic> item) => CaregiverCard(
        key: ValueKey(item['caregiver_id']),
        item: item,
        repository: widget.repository,
        open: c.busy || c.stale ? null : () => _showProfile(item),
        contact: c.busy || c.stale ? null : () => _contact(item),
      );

  Widget _listingDetails(Map<String, dynamic> item) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionSurface(
            tone: SectionTone.caregivers,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CaregiverHeader(item: item, repository: widget.repository),
              const SizedBox(height: 10),
              const Text('Perfil autodeclarado · Sin verificación profesional'),
            ]),
          ),
          _profileSection('Presentación', item['introduction']),
          _profileSection('Servicios', item['services'], services: true),
          _profileSection('Disponibilidad declarada', item['availability']),
          _profileSection(
              'Experiencia declarada',
              item['years_experience'] is num
                  ? '${item['years_experience']} años'
                  : 'Sin información'),
          _profileSection('Reseñas', null,
              action: TextButton(
                onPressed: c.busy || c.stale
                    ? null
                    : () => _openReviews(item['caregiver_id'] as String),
                child: const Text('Ver reseñas'),
              )),
          Align(
              alignment: Alignment.centerLeft,
              child: ReportAction(
                contentType: 'caregiver_profile',
                contentRef: item['caregiver_id'] as String,
              )),
        ],
      );

  Widget _profileSection(String heading, Object? value,
      {bool services = false, Widget? action}) {
    final label =
        value is String && value.trim().isNotEmpty ? value : 'Sin información';
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SectionSurface(
        tone: SectionTone.caregivers,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(
              header: true,
              child: Text(heading,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800))),
          const SizedBox(height: 4),
          if (action != null)
            action
          else if (services)
            CaregiverServices(label)
          else
            Text(label),
        ]),
      ),
    );
  }

  List<Widget> _inbox() => [
        const SizedBox(height: 16),
        Text('Mis consultas', style: Theme.of(context).textTheme.titleLarge),
        if (c.data != null && c.items.isEmpty)
          const Padding(
              padding: EdgeInsets.all(20),
              child: Text('Todavía no tienes consultas.')),
        for (final item in c.items)
          Card(
              child: ListTile(
                  key: Key('inquiry-${item['inquiry_id']}'),
                  title: Text(item['other_name'] as String? ?? 'Integrante'),
                  subtitle: Text(marketStatus(item['status'])),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: c.busy
                      ? null
                      : () => _openInquiry(item['inquiry_id'] as String))),
      ];
  List<Widget> _conversation() => [
        const SizedBox(height: 16),
        Text(
            c.view == MarketView.compose
                ? 'Nueva consulta'
                : 'Conversación · ${marketStatus(c.data?['status'])}',
            style: Theme.of(context).textTheme.titleLarge),
        const Text(
            'Evita compartir diagnósticos, contraseñas o información privada del adulto mayor en esta consulta.'),
        for (final message in c.items)
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            message['is_mine'] == true
                                ? 'Tú'
                                : message['author_name'] as String? ??
                                    'Integrante',
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        SelectableText(message['text'] as String? ?? ''),
                      ]))),
        if (c.view == MarketView.conversation && c.data != null)
          Wrap(spacing: 12, runSpacing: 8, children: [
            if (c.data!['can_accept'] == true)
              OutlinedButton(
                  onPressed:
                      c.busy || c.stale ? null : () => _state('accepted'),
                  child: const Text('Aceptar consulta')),
            if (c.data!['can_reopen'] == true)
              OutlinedButton(
                  onPressed: c.busy || c.stale ? null : () => _state('pending'),
                  child: const Text('Reabrir consulta')),
            if (!c.closed)
              TextButton(
                  onPressed:
                      c.busy || c.stale ? null : () => _state('discarded'),
                  child: const Text('Cerrar consulta')),
          ]),
      ];
}

class MarketProfileForm extends StatefulWidget {
  final Map<String, dynamic> initial;
  final bool busy;
  final VoidCallback onDirty;
  final MarketRepository? repository;
  final int avatarRevision;
  final Future<void> Function(Map<String, dynamic>) onSave;
  const MarketProfileForm(
      {super.key,
      required this.initial,
      required this.busy,
      required this.onDirty,
      required this.onSave,
      this.repository,
      this.avatarRevision = 0});
  @override
  State<MarketProfileForm> createState() => _ProfileState();
}

class _ProfileState extends State<MarketProfileForm> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _fields;
  late bool _published;
  late final Listenable _fieldChanges;
  static const definitions = {
    'display_name': ('Nombre público', 2, 80),
    'commune': ('Comuna', 2, 80),
    'introduction': ('Presentación', 10, 1200),
    'services': ('Servicios', 2, 400),
    'availability': ('Disponibilidad', 2, 200),
    'years_experience': ('Experiencia (años)', 0, 2),
  };
  static const hints = {
    'display_name': 'Nombre con el que quieres presentarte.',
    'commune': 'Comuna en la que ofreces atención.',
    'introduction': 'Cuenta brevemente cómo trabajas.',
    'services': 'Puedes separar los servicios con comas.',
    'availability': 'Indica tus días u horarios disponibles.',
    'years_experience': 'Si estás empezando, puedes indicar 0.',
  };

  @override
  void initState() {
    super.initState();
    _published = widget.initial['published'] == true;
    _fields = {
      for (final k in definitions.keys)
        k: TextEditingController(
            text: widget.initial[k]?.toString() ??
                (k == 'years_experience' ? '0' : ''))
    };
    _fieldChanges = Listenable.merge(_fields.values);
  }

  bool _complete(String key) {
    final text = _fields[key]!.text.trim();
    if (key != 'years_experience') return text.length >= definitions[key]!.$2;
    final years = int.tryParse(text);
    return years != null && years >= 0 && years <= 60;
  }

  Map<String, dynamic> _preview() => {
        ...widget.initial,
        for (final field in _fields.entries)
          field.key: field.key == 'years_experience'
              ? (widget.initial.containsKey(field.key) ||
                      _fields[field.key]!.text != '0'
                  ? int.tryParse(field.value.text.trim())
                  : null)
              : field.value.text.trim(),
      };

  @override
  void dispose() {
    for (final f in _fields.values) {
      f.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
      key: _form,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 16),
        Text('Mi perfil de servicios',
            style: Theme.of(context).textTheme.titleLarge),
        const Text(
            'Los datos publicados podrán ser vistos por familias registradas. No incluyas documentos de identidad ni información de pacientes.'),
        for (final entry in definitions.entries) ...[
          if (entry.key == 'display_name' || entry.key == 'services')
            Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                    entry.key == 'display_name'
                        ? 'Información pública'
                        : 'Servicios y horario',
                    style: Theme.of(context).textTheme.titleMedium)),
          Padding(
              padding: const EdgeInsets.only(top: 16),
              child: TextFormField(
                key: Key('market-profile-${entry.key}'),
                controller: _fields[entry.key],
                enabled: !widget.busy,
                keyboardType: entry.key == 'years_experience'
                    ? TextInputType.number
                    : TextInputType.text,
                maxLines: ['introduction', 'services', 'availability']
                        .contains(entry.key)
                    ? 4
                    : 1,
                maxLength: entry.value.$3,
                onChanged: (_) => widget.onDirty(),
                decoration: InputDecoration(
                    labelText: entry.value.$1,
                    helperText: hints[entry.key],
                    helperMaxLines: 4),
                validator: (v) {
                  if (entry.key == 'years_experience') {
                    final n = int.tryParse(v ?? '');
                    return n == null || n < 0 || n > 60
                        ? 'Ingresa un número entre 0 y 60'
                        : null;
                  }
                  return (v?.trim().length ?? 0) < entry.value.$2
                      ? 'Completa este campo (mínimo ${entry.value.$2} caracteres)'
                      : null;
                },
              )),
        ],
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Publicar mi perfil para las familias'),
            value: _published,
            onChanged: widget.busy
                ? null
                : (value) {
                    setState(() => _published = value);
                    widget.onDirty();
                  }),
        ElevatedButton(
            key: const Key('market-profile-save'),
            onPressed: widget.busy
                ? null
                : () async {
                    if (!_form.currentState!.validate()) return;
                    await widget.onSave({
                      for (final entry in _fields.entries)
                        entry.key: entry.key == 'years_experience'
                            ? int.parse(entry.value.text)
                            : entry.value.text.trim(),
                      'published': _published,
                      'version': widget.initial['version'] ?? 0
                    });
                  },
            child: const Text('Guardar perfil')),
        const SizedBox(height: 12),
        ListenableBuilder(
            listenable: _fieldChanges,
            builder: (context, _) {
              final missing =
                  definitions.keys.where((key) => !_complete(key)).toList();
              final done = definitions.length - missing.length;
              return SectionSurface(
                  tone: SectionTone.caregivers,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            'Perfil: $done de ${definitions.length} campos completos'),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                            value: done / definitions.length,
                            semanticsLabel: 'Progreso del perfil'),
                        if (missing.isNotEmpty)
                          Text(
                              'Falta completar: ${missing.map((key) => definitions[key]!.$1).join(', ')}'),
                      ]));
            }),
        if (widget.repository case final repository?)
          ExpansionTile(
            title: const Text('Vista previa: así te ven las familias'),
            children: [
              ListenableBuilder(
                  listenable: _fieldChanges,
                  builder: (context, _) => CaregiverCard(
                        key: ValueKey(widget.avatarRevision),
                        item: _preview(),
                        repository: repository,
                        open: null,
                        contact: null,
                        preview: true,
                      )),
            ],
          ),
      ]));
}

/// Estado que la consola dio al perfil propio; null si no aplica.
String? reviewStatusMessage(String? status) => switch (status) {
      'pending' =>
        'Tu perfil está en revisión. Las familias lo verán cuando sea aprobado.',
      'approved' => 'Tu perfil está aprobado y visible para las familias.',
      'suspended' => 'Tu perfil está suspendido: las familias no lo ven.',
      'removed' =>
        'Tu perfil fue retirado por moderación: las familias no lo ven.',
      _ => null,
    };
