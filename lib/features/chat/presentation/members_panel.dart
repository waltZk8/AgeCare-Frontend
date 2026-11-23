import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_exception.dart';
import '../../auth/domain/session_user.dart';
import '../data/chat_repository.dart';
import 'chat_panel.dart';

class MembersPanel extends ConsumerStatefulWidget {
  final String patientId;
  final VoidCallback onAccessLost;
  const MembersPanel(
      {super.key, required this.patientId, required this.onAccessLost});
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

  @override
  void dispose() {
    _cancel.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_error!),
                TextButton(
                    onPressed: () {
                      setState(() => _loading = true);
                      _load();
                    },
                    child: const Text('Reintentar'))
              ])));
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Integrantes del círculo',
          style: TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      for (final member in _members)
        Card(
            child: ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(member.name),
                subtitle: Text(
                    '${member.role.label}${member.isOwner ? ' · Responsable' : ''}'))),
    ]);
  }
}
