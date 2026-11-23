import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/network/api_exception.dart';
import '../../domain/session_user.dart';
import '../providers/session_provider.dart';
import '../providers/auth_providers.dart';
import '../../data/auth_repository.dart';

class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key});
  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends ConsumerState<AccountScreen> {
  final _confirmationCode = TextEditingController();
  bool _busy = false;
  String? _message;
  @override
  void dispose() {
    _confirmationCode.dispose();
    super.dispose();
  }

  Future<void> _act(Future<String> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final result = await action();
      if (mounted) setState(() => _message = result);
    } catch (error) {
      if (mounted) {
        setState(() => _message = error is ApiException
            ? error.message
            : 'No pudimos completar la acción. Vuelve a intentarlo.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider).valueOrNull;
    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Mi cuenta')),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(24), children: [
        Text(user.fullName, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 12),
        if (!user.isAssisted) Text(user.email),
        Text('Perfil: ${user.profile.label}'),
        const SizedBox(height: 24),
        if (user.isAssisted) ...[
          const Text('Entras a AgeCare con un código de tu familia.'),
          const SizedBox(height: 16),
          ElevatedButton(
              onPressed: () => context.go('/shell'),
              child: const Text('Ir a mi círculo')),
        ] else if (!user.emailVerified) ...[
          const Text('Confirma tu correo para continuar',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text(
              'Pega aquí el código numérico del correo de AgeCare. Vence en 15 minutos. También puedes pegar un enlace anterior.'),
          const SizedBox(height: 16),
          TextField(
              key: const Key('confirmation-code'),
              controller: _confirmationCode,
              enabled: !_busy,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                  labelText: 'Código de 12 dígitos o enlace anterior')),
          ElevatedButton(
              key: const Key('account-verify-email'),
              onPressed: _busy
                  ? null
                  : () => _act(() async {
                        late final String code;
                        try {
                          code = AuthRepository.parseConfirmation(
                              _confirmationCode.text);
                        } on FormatException {
                          return 'Revisa el código o enlace recibido por correo.';
                        }
                        final confirmedUserId = await ref
                            .read(authRepositoryProvider)
                            .verifyEmail(code);
                        if (confirmedUserId != user.id) {
                          return 'El código corresponde a otra cuenta. Entra con el correo destinatario.';
                        }
                        await ref
                            .read(sessionProvider.notifier)
                            .reloadAccount();
                        _confirmationCode.clear();
                        return 'Tu correo está confirmado.';
                      }),
              child: const Text('Confirmar correo')),
          const SizedBox(height: 12),
          ElevatedButton(
              key: const Key('account-check-email'),
              onPressed: _busy
                  ? null
                  : () => _act(() async {
                        await ref
                            .read(sessionProvider.notifier)
                            .reloadAccount();
                        return ref
                                    .read(sessionProvider)
                                    .valueOrNull
                                    ?.emailVerified ==
                                true
                            ? 'Tu correo está confirmado.'
                            : 'Tu correo todavía no está confirmado.';
                      }),
              child: const Text('Ya confirmé mi correo')),
          const SizedBox(height: 12),
          OutlinedButton(
              onPressed: _busy
                  ? null
                  : () => _act(() async {
                        final status = await ref
                            .read(authRepositoryProvider)
                            .resendConfirmation();
                        return switch (status) {
                          'sent' =>
                            'Se aceptó el envío. Revisa tu bandeja y spam.',
                          'verified' =>
                            'Este correo ya está confirmado. Comprueba el estado.',
                          'recently_sent' ||
                          'cooldown' =>
                            'Ya se solicitó un mensaje recientemente. Revisa tu bandeja.',
                          _ =>
                            'El envío no está confirmado. Espera y vuelve a intentarlo.',
                        };
                      }),
              child: const Text('Reenviar confirmación')),
        ] else ...[
          const Text('Correo confirmado'),
          const SizedBox(height: 16),
          ElevatedButton(
              onPressed: () => context.go('/shell'),
              child: const Text('Ir a mi círculo')),
        ],
        if (_message != null) ...[
          const SizedBox(height: 16),
          Text(_message!, key: const Key('account-message'))
        ],
        const SizedBox(height: 28),
        OutlinedButton(
            key: const Key('logout'),
            onPressed: _busy
                ? null
                : () => _act(() async {
                      await ref.read(sessionProvider.notifier).logout();
                      return 'Sesión cerrada.';
                    }),
            child: const Text('Cerrar sesión')),
      ])),
    );
  }
}
