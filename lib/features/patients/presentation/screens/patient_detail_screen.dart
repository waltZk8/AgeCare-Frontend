import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/domain/enums.dart';
import '../../../../core/network/api_exception.dart';
import '../../../auth/domain/session_user.dart';
import '../providers/patients_providers.dart';
import 'invitation_screen.dart';
import 'circle_overview.dart';

class PatientDetailScreen extends ConsumerStatefulWidget {
  final String patientId;
  final bool embedded;
  final ValueChanged<bool>? onDraftChanged;
  const PatientDetailScreen(
      {super.key,
      required this.patientId,
      this.embedded = false,
      this.onDraftChanged});
  @override
  ConsumerState<PatientDetailScreen> createState() =>
      _PatientDetailScreenState();
}

class _PatientDetailScreenState extends ConsumerState<PatientDetailScreen> {
  final _email = TextEditingController();
  RoleType _role = RoleType.caregiver;
  bool _busy = false;
  String? _message;
  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _invite() async {
    if (_busy) return;
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim())) {
      setState(() => _message = 'Ingresa un correo válido.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final result = await ref
          .read(circleRepositoryProvider)
          .invite(widget.patientId, _email.text, _role);
      if (mounted) {
        _email.clear();
        widget.onDraftChanged?.call(false);
        setState(() => _message = result['delivery_status'] == 'sent'
            ? 'Se aceptó el envío de la invitación. La recepción debe comprobarla su destinatario.'
            : 'Se creó la invitación, pero el envío por correo no está confirmado. Revisa antes de volver a enviarla.');
      }
    } catch (error) {
      if (mounted) {
        setState(() => _message = error is ApiException
            ? error.message
            : 'No pudimos confirmar la invitación. Actualiza antes de repetir.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final patient = ref.watch(patientDetailProvider(widget.patientId));
    final memberships = ref.watch(myPatientsProvider).valueOrNull ?? [];
    final owner = memberships.any((p) => p.id == widget.patientId && p.isOwner);
    final body = patient.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(error is ApiException
                  ? error.message
                  : 'No pudimos consultar la ficha.'),
              const SizedBox(height: 16),
              OutlinedButton(
                  onPressed: () {
                    ref.invalidate(myPatientsProvider);
                    ref.invalidate(patientDetailProvider(widget.patientId));
                    context.go('/shell');
                  },
                  child: const Text('Volver y actualizar círculos')),
            ],
          )),
      data: (p) => SafeArea(
          child: ListView(padding: const EdgeInsets.all(24), children: [
        Text(p.fullName, style: Theme.of(context).textTheme.headlineSmall),
        if (p.age != null) Text('${p.age} años'),
        const SizedBox(height: 12),
        const Text(
            'Esta ficha contiene los datos de la persona cuidada. El círculo reúne a quienes la acompañan y define sus permisos.'),
        const SizedBox(height: 16),
        CircleOverview(patientId: widget.patientId),
        const Text('Padecimientos registrados',
            style: TextStyle(fontWeight: FontWeight.bold)),
        Text(p.conditions.isEmpty ? 'Sin registros' : p.conditions.join(', ')),
        const SizedBox(height: 16),
        const Text('Notas de la ficha',
            style: TextStyle(fontWeight: FontWeight.bold)),
        Text(p.notes?.isNotEmpty == true ? p.notes! : 'Sin notas'),
        if (owner) ...[
          const SizedBox(height: 28),
          const Text('Invitar a tu círculo',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          TextField(
              controller: _email,
              onChanged: (value) => widget.onDraftChanged
                  ?.call(value.isNotEmpty || _role != RoleType.caregiver),
              enabled: !_busy,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                  labelText: 'Correo de la persona invitada')),
          const SizedBox(height: 12),
          DropdownButtonFormField<RoleType>(
              initialValue: _role,
              decoration:
                  const InputDecoration(labelText: 'Perfil de la invitación'),
              items: RoleType.values
                  .map((r) => DropdownMenuItem(value: r, child: Text(r.label)))
                  .toList(),
              onChanged: _busy
                  ? null
                  : (r) {
                      if (r != null) {
                        setState(() => _role = r);
                        widget.onDraftChanged?.call(true);
                      }
                    }),
          const SizedBox(height: 12),
          ElevatedButton(
              onPressed: _busy ? null : _invite,
              child: const Text('Enviar invitación')),
          if (_message != null) ...[
            const SizedBox(height: 12),
            Text(_message!)
          ],
        ],
      ])),
    );
    return widget.embedded
        ? body
        : Scaffold(
            appBar: AppBar(title: const Text('Ficha de cuidado')), body: body);
  }
}
