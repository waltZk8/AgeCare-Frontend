import '../../core/diagnostics/usage_events.dart';
import '../moderation/report_action.dart';
import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/domain/enums.dart';
import '../../core/network/api_exception.dart';
import '../../core/utils/photo_mime.dart';
import '../photos/photos_panel.dart';
import '../auth/presentation/providers/session_provider.dart';
import 'market_controller.dart';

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
  bool _editingAvatar = false;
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
        c.view != MarketView.compose) {
      c.load(requestedPage: c.page);
    }
  }

  Future<bool> _leaveDraft() async {
    if (c.busy || _editingAvatar) return false;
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

  Future<void> _back() async {
    if (!await _leaveDraft() || !mounted) return;
    if (_listingId != null) {
      setState(() => _listingId = null);
    } else if ([MarketView.conversation, MarketView.compose].contains(c.view)) {
      await c.load(target: MarketView.inbox);
    } else {
      context.pop();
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

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_dirty &&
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
          backgroundColor: SectionTone.photos.background(context),
          bottomNavigationBar: [MarketView.conversation, MarketView.compose]
                      .contains(c.view) &&
                  !c.closed &&
                  !c.denied
              ? Padding(
                  padding: EdgeInsets.only(
                      bottom: MediaQuery.viewInsetsOf(context).bottom),
                  child: SafeArea(
                      top: false,
                      child: Center(
                          heightFactor: 1,
                          child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 720),
                              child: Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(20, 8, 20, 12),
                                  child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        TextField(
                                            key: const Key('market-message'),
                                            controller: _message,
                                            enabled: !c.busy &&
                                                !c.stale &&
                                                c.pending == null,
                                            minLines: 1,
                                            maxLines: 3,
                                            maxLength: 2000,
                                            onChanged: (_) => setState(() =>
                                                _dirty =
                                                    _message.text.isNotEmpty),
                                            decoration: const InputDecoration(
                                                labelText: 'Tu mensaje')),
                                        ElevatedButton(
                                            key: const Key('market-send'),
                                            onPressed: c.busy || c.stale
                                                ? null
                                                : _send,
                                            child: Text(c.pending == null
                                                ? 'Enviar mensaje'
                                                : 'Reintentar el mismo envío')),
                                      ]))))))
              : null,
          appBar: AppBar(
              backgroundColor: SectionTone.photos.background(context),
              title: Text(
                MediaQuery.sizeOf(context).width < 480 &&
                        MediaQuery.textScalerOf(context).scale(16) > 24
                    ? (_listingId == null ? 'Cuidadoras' : 'Perfil')
                    : (_listingId == null
                        ? 'Cuidadoras y cuidadores'
                        : 'Perfil de servicios'),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              leading: IconButton(
                  tooltip: 'Volver',
                  onPressed: _back,
                  icon: const Icon(Icons.arrow_back)),
              actions: [
                if (_listingId == null)
                  IconButton(
                      tooltip: 'Actualizar consultas',
                      onPressed: c.busy || c.view == MarketView.compose
                          ? null
                          : () => _view(c.view, page: c.page),
                      icon: const Icon(Icons.refresh))
              ]),
          body: SafeArea(
              child: Center(
                  child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
                controller: _contentScroll,
                key: PageStorageKey((c.view, _listingId)),
                padding: const EdgeInsets.all(20),
                children: [
                  if (_listingId == null) ...[
                    const Text(
                        'Un espacio de contacto entre familias y personas cuidadoras. Los perfiles son declarados por sus titulares; AgeCare no acredita sus credenciales ni garantiza disponibilidad.'),
                    const SizedBox(height: 12),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      OutlinedButton(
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
                          onPressed:
                              c.busy ? null : () => _view(MarketView.inbox),
                          child: const Text('Mis consultas')),
                    ]),
                    const SizedBox(height: 16),
                  ],
                  if (c.error != null)
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child:
                            Semantics(liveRegion: true, child: Text(c.error!))),
                  if (c.feedback != null) Text(c.feedback!),
                  if (c.loading) const LinearProgressIndicator(),
                  if (!c.loading && !c.denied) ...[
                    if (c.view == MarketView.catalog) ..._catalog(),
                    if (c.view == MarketView.inbox) ..._inbox(),
                    if (c.view == MarketView.profile && c.data != null) ...[
                      if (!c.stale)
                        _MarketAvatar(
                          repository: widget.repository,
                          path: '/profile/assets/avatar',
                          editable: true,
                          onEditing: (value) =>
                              setState(() => _editingAvatar = value),
                        ),
                      const Divider(height: 36),
                      MarketProfileForm(
                          key: ValueKey(
                              'profile-${c.data?['profile']?['version'] ?? 0}'),
                          initial: Map<String, dynamic>.from(
                              c.data?['profile'] as Map? ?? {}),
                          busy: c.busy || c.stale || _editingAvatar,
                          onDirty: () => setState(() => _dirty = true),
                          onSave: (data) async {
                            if (await c.saveProfile(data) && mounted) {
                              setState(() => _dirty = false);
                            }
                          }),
                    ],
                    if ([MarketView.conversation, MarketView.compose]
                        .contains(c.view))
                      ..._conversation(),
                    if (_listingId == null &&
                        (c.data?['has_more'] == true || c.page > 1))
                      Wrap(
                          spacing: 12,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            TextButton(
                                onPressed: c.busy || c.page == 1
                                    ? null
                                    : () => _view(c.view, page: c.page - 1),
                                child: const Text('Página anterior')),
                            Text('Página ${c.page}'),
                            TextButton(
                                onPressed: c.busy || c.data?['has_more'] != true
                                    ? null
                                    : () => _view(c.view, page: c.page + 1),
                                child: const Text('Página siguiente')),
                          ]),
                  ],
                ]),
          ))),
        ),
      );
  List<Widget> _catalog() {
    final selected = c.items
        .where(
          (item) => item['caregiver_id'] == _listingId,
        )
        .firstOrNull;
    if (selected != null && !c.stale) return [_listingDetails(selected)];
    return [
      const SizedBox(height: 16),
      TextField(
          key: const Key('market-search'),
          controller: _search,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Comuna o servicio'),
          onSubmitted: (q) => _view(MarketView.catalog, search: q.trim())),
      ElevatedButton(
          onPressed: c.busy
              ? null
              : () => _view(MarketView.catalog, search: _search.text.trim()),
          child: const Text('Buscar')),
      if (c.data != null && c.items.isEmpty)
        const Padding(
            padding: EdgeInsets.all(20),
            child: Text(
                'No hay perfiles publicados para esta búsqueda. No se muestran personas de ejemplo como si fueran profesionales disponibles.')),
      for (final item in c.items)
        Card(
          color: SectionTone.photos.tint(context),
          child: ListTile(
            key: Key('listing-${item['caregiver_id']}'),
            leading: const CircleAvatar(child: Icon(Icons.person_outline)),
            title: Text(item['display_name'] as String? ?? 'Cuidador'),
            subtitle: Text(item['commune'] as String? ?? ''),
            trailing: const Icon(Icons.chevron_right),
            onTap: c.busy || c.stale
                ? null
                : () =>
                    setState(() => _listingId = item['caregiver_id'] as String),
          ),
        ),
    ];
  }

  Widget _listingDetails(Map<String, dynamic> item) => Card(
      child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (item['has_avatar'] == true)
              _MarketAvatar(
                key: ValueKey(item['caregiver_id']),
                repository: widget.repository,
                path: '/caregivers/${item['caregiver_id']}/assets/avatar',
              ),
            const SizedBox(height: 12),
            Text(item['display_name'] as String? ?? 'Cuidador',
                style: Theme.of(context).textTheme.headlineSmall),
            Text(item['commune'] as String? ?? ''),
            const SizedBox(height: 8),
            const Text('Perfil autodeclarado · Sin verificación profesional'),
            const Divider(height: 30),
            ReportAction(
                contentType: 'caregiver_profile',
                contentRef: item['caregiver_id'] as String),
            _profileSection('Presentación', item['introduction']),
            _profileSection('Servicios', item['services']),
            _profileSection('Disponibilidad declarada', item['availability']),
            _profileSection('Experiencia declarada',
                '${item['years_experience'] ?? 0} años'),
            ElevatedButton(
                key: Key('contact-${item['caregiver_id']}'),
                onPressed: c.busy
                    ? null
                    : () {
                        _message.clear();
                        _dirty = false;
                        _listingId = null;
                        final prior = item['existing_inquiry'] as Map?;
                        if (prior != null) {
                          unawaited(
                              _openInquiry(prior['inquiry_id'] as String));
                        } else {
                          c.compose(item['caregiver_id'] as String);
                        }
                      },
                child: Text(item['existing_inquiry'] == null
                    ? 'Enviar consulta'
                    : 'Ver conversación')),
          ])));
  Widget _profileSection(String heading, Object? value) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(heading, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(value is String && value.trim().isNotEmpty
              ? value
              : 'Sin información'),
        ]),
      );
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

class _MarketAvatar extends ConsumerStatefulWidget {
  final MarketRepository repository;
  final String path;
  final bool editable;
  final ValueChanged<bool>? onEditing;
  const _MarketAvatar({
    super.key,
    required this.repository,
    required this.path,
    this.editable = false,
    this.onEditing,
  });

  @override
  ConsumerState<_MarketAvatar> createState() => _MarketAvatarState();
}

class _MarketAvatarState extends ConsumerState<_MarketAvatar> {
  final _cancel = CancelToken();
  MemoryImage? _image;
  String? _feedback;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final data = await widget.repository.read(widget.path, {}, _cancel);
      final encoded = data['content_base64'];
      if (data['media_type'] != 'image/jpeg' ||
          encoded is! String ||
          encoded.isEmpty ||
          encoded.length > 2800000) {
        throw const FormatException('Foto inválida');
      }
      if (!mounted) return;
      final previous = _image;
      if (previous != null) unawaited(previous.evict());
      _image = MemoryImage(base64Decode(encoded));
    } catch (error) {
      if (mounted && !(error is ApiException && error.statusCode == 404)) {
        _feedback = 'No pudimos cargar la foto de perfil.';
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickAvatar() async {
    if (_busy) return;
    widget.onEditing?.call(true);
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      final bytes = await ref.read(photoPickerProvider)();
      if (!mounted || bytes == null) return;
      final mime = detectPhotoMime(bytes);
      final preview = MemoryImage(bytes);
      bool? confirmed;
      try {
        confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            scrollable: true,
            title: const Text('Guardar foto de perfil'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image(
                    image: preview,
                    height: 152,
                    fit: BoxFit.contain,
                    semanticLabel: 'Foto seleccionada'),
                const SizedBox(height: 12),
                const Text(
                    'Las cuentas familiares podrán verla cuando publiques tu perfil de servicios.'),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Guardar foto'),
              ),
            ],
          ),
        );
      } finally {
        unawaited(preview.evict());
      }
      if (!mounted || confirmed != true) return;
      await widget.repository.write(
          'PUT',
          widget.path,
          {
            'media_type': mime,
            'content_base64': base64Encode(bytes),
          },
          _cancel);
      if (!mounted) return;
      _feedback = 'Foto guardada.';
      await _load();
    } catch (error) {
      if (mounted) {
        _feedback = switch (error) {
          ApiException(:final message) => message,
          FormatException(:final message) => message,
          _ =>
            'No pudimos guardar la foto. Actualiza el perfil y revisa el resultado.',
        };
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        widget.onEditing?.call(false);
      }
    }
  }

  @override
  void dispose() {
    _cancel.cancel();
    final image = _image;
    if (image != null) unawaited(image.evict());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 36,
          child: image == null
              ? const Icon(Icons.person_outline)
              : ClipOval(
                  child: Image(
                    image: image,
                    width: 72,
                    height: 72,
                    fit: BoxFit.cover,
                    semanticLabel: 'Foto del perfil de cuidados',
                    errorBuilder: (_, __, ___) =>
                        const Icon(Icons.person_outline),
                  ),
                ),
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_feedback != null)
          Semantics(liveRegion: true, child: Text(_feedback!)),
        if (widget.editable) const SizedBox(height: 12),
        if (widget.editable)
          OutlinedButton.icon(
            onPressed: _busy ? null : _pickAvatar,
            icon: const Icon(Icons.photo_camera_outlined),
            label: Text(image == null
                ? 'Añadir foto de perfil'
                : 'Cambiar foto de perfil'),
          ),
      ],
    );
  }
}

class MarketProfileForm extends StatefulWidget {
  final Map<String, dynamic> initial;
  final bool busy;
  final VoidCallback onDirty;
  final Future<void> Function(Map<String, dynamic>) onSave;
  const MarketProfileForm(
      {super.key,
      required this.initial,
      required this.busy,
      required this.onDirty,
      required this.onSave});
  @override
  State<MarketProfileForm> createState() => _ProfileState();
}

class _ProfileState extends State<MarketProfileForm> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _fields;
  late bool _published;
  static const definitions = {
    'display_name': ('Nombre público', 2, 80),
    'commune': ('Comuna', 2, 80),
    'introduction': ('Presentación', 10, 1200),
    'services': ('Servicios que ofreces', 2, 400),
    'availability': ('Disponibilidad', 2, 200),
    'years_experience': ('Años de experiencia', 0, 2),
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
  }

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
        for (final entry in definitions.entries)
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
                decoration: InputDecoration(labelText: entry.value.$1),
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
      ]));
}
