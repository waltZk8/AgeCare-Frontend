import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/domain/enums.dart';
import '../../../auth/domain/session_user.dart';
import '../../../auth/presentation/providers/session_provider.dart';
import '../../data/circle_repository.dart';
import '../providers/patients_providers.dart';

final circleRepositoryProvider =
    Provider((ref) => CircleRepository(ref.watch(apiClientProvider)));

class InvitationScreen extends ConsumerStatefulWidget {
  const InvitationScreen({super.key});
  @override
  ConsumerState<InvitationScreen> createState() => _InvitationScreenState();
}

class _InvitationScreenState extends ConsumerState<InvitationScreen> {
  final _input = TextEditingController();
  String? _token, _error;
  Map<String, dynamic>? _preview;
  bool _busy = false;
  bool _confirmedPerson = false;
  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _run(bool accept) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = ref.read(circleRepositoryProvider);
      if (accept && _preview != null && _token != null) {
        await repo.accept(_token!, _preview!['patient_id'] as String);
        ref.invalidate(myPatientsProvider);
        ref.invalidate(patientPageProvider);
        if (mounted) context.go('/shell');
      } else {
        final token = CircleRepository.parseInvitation(_input.text);
        final preview = await repo.preview(token);
        if (mounted) {
          setState(() {
            _preview = preview;
            _token = token;
            _confirmedPerson = false;
          });
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _preview = null;
          _token = null;
          _error = error is ApiException
              ? error.message
              : error is FormatException
                  ? error.message
                  : 'No pudimos comprobar la invitación. Intenta nuevamente.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(sessionProvider).valueOrNull;
    final isElderInvitation = _preview?['role'] == 'elder';
    return Scaffold(
      appBar: AppBar(title: const Text('Aceptar invitación')),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(24), children: [
        const Text(
            'Copia el código numérico recibido por correo. También puedes pegar un enlace anterior. Antes de incorporarte podrás revisar la persona y la cuenta destinataria.'),
        const SizedBox(height: 16),
        TextField(
            key: const Key('invitation-input'),
            controller: _input,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => setState(() {
                  _preview = null;
                  _token = null;
                  _confirmedPerson = false;
                }),
            decoration: const InputDecoration(
                labelText: 'Código de 12 dígitos o enlace anterior')),
        const SizedBox(height: 16),
        ElevatedButton(
            key: const Key('invitation-preview'),
            onPressed: _busy ? null : () => _run(false),
            child: const Text('Revisar invitación')),
        if (_error != null) ...[const SizedBox(height: 16), Text(_error!)],
        if (_preview != null) ...[
          const SizedBox(height: 24),
          Text('Persona: ${_preview!['patient_name']}'),
          Text('Responsable: ${_preview!['responsible_name']}'),
          Text('Cuenta: ${_preview!['account_email']}'),
          Text(
              'Perfil: ${RoleType.fromApi(_preview!['role'] as String).label}'),
          if (isElderInvitation) ...[
            const SizedBox(height: 12),
            if (account != null)
              Text('Nombre de tu cuenta: ${account.fullName}'),
            const Text(
              'La ficha reúne tus cuidados dentro de este círculo. Si el nombre de la ficha te causa dudas, consulta con quien te invitó antes de aceptar.',
            ),
            CheckboxListTile(
              key: const Key('invitation-confirm-person'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Esta ficha me corresponde'),
              value: _confirmedPerson,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _confirmedPerson = value == true),
            ),
          ],
          const SizedBox(height: 16),
          ElevatedButton(
              key: const Key('invitation-accept'),
              onPressed: _busy || (isElderInvitation && !_confirmedPerson)
                  ? null
                  : () => _run(true),
              child: const Text('Aceptar y entrar al círculo')),
        ],
      ])),
    );
  }
}
