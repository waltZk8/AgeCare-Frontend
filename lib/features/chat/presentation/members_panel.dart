import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/providers/core_providers.dart';
import '../../auth/domain/session_user.dart';
import '../data/chat_repository.dart';
import 'chat_panel.dart';

final removeMemberProvider = Provider<
        Future<void> Function(
            String patientId, String memberId, CancelToken cancel)>(
    (ref) => (patientId, memberId, cancel) => guardApiCall(() async {
          await ref.read(apiClientProvider).dio.delete<void>(
              '/patients/$patientId/members/$memberId',
              cancelToken: cancel);
        }));

class MembersPanel extends ConsumerStatefulWidget {
  final String patientId;
  final VoidCallback onAccessLost;
  final List<Widget> actions;
  const MembersPanel({
    super.key,
    required this.patientId,
    required this.onAccessLost,
    this.actions = const [],
  });
  @override
  ConsumerState<MembersPanel> createState() => _MembersPanelState();
}

class _MembersPanelState extends ConsumerState<MembersPanel> {
  final _cancel = CancelToken();
  List<CircleMember> _members = const [];
  String? _error;
  bool _loading = true;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final members = await ref
          .read(chatRepositoryProvider)
          .members(widget.patientId, _cancel);
      if (mounted) {
        setState(() {
          _members = members;
          _loading = false;
          _error = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException && [401, 403, 404].contains(e.statusCode)) {
        widget.onAccessLost();
        return;
      }
      setState(() {
        _loading = false;
        _error =
            'No pudimos consultar los integrantes. Revisa tu conexión y reintenta.';
      });
    }
  }

  bool _removing = false;

  Future<void> _remove(CircleMember member) async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                scrollable: true,
                title: Text('¿Sacar a ${member.name}?'),
                content: const Text(
                    'Dejará de ver de inmediato la ficha y el chat de este círculo. Lo que registró se conserva. Para volver necesitará una invitación nueva.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancelar')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Sacar del círculo')),
                ]));
    if (confirmed != true || !mounted || _removing) return;
    setState(() => _removing = true);
    String message = '${member.name} ya no forma parte del círculo.';
    try {
      await ref.read(removeMemberProvider)(
          widget.patientId, member.memberId!, _cancel);
    } catch (e) {
      message = e is ApiException && e.statusCode != 0
          ? e.message
          : 'No pudimos confirmar el cambio. Revisa la lista antes de repetirlo.';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    await _load();
    if (mounted) setState(() => _removing = false);
  }

  @override
  void dispose() {
    _cancel.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      ...widget.actions,
      Text('Integrantes del círculo',
          style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 12),
      if (_loading) const LinearProgressIndicator(),
      if (!_loading && _error != null) ...[
        Text(_error!),
        TextButton(
          onPressed: () {
            setState(() => _loading = true);
            _load();
          },
          child: const Text('Reintentar'),
        ),
      ],
      if (!_loading && _error == null)
        for (final member in _members)
          Card(
              child: ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(member.name),
                  subtitle: Text(
                      '${member.role.label}${member.isOwner ? ' · Responsable' : ''}'),
                  trailing: member.memberId == null
                      ? null
                      : IconButton(
                          key: Key('remove-member-${member.memberId}'),
                          tooltip: 'Sacar del círculo',
                          icon: const Icon(Icons.person_remove_outlined),
                          onPressed:
                              _removing ? null : () => _remove(member)))),
    ]);
  }
}
