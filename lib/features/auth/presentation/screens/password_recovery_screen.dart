import '../../../../core/theme/action_feedback_layout.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/network/api_exception.dart';

typedef RecoveryCall = Future<void> Function(
    String path, Map<String, String> data, CancelToken cancel);
final recoveryCallProvider = Provider<RecoveryCall>(
    (ref) => (path, data, cancel) => guardApiCall(() async {
          await ref.read(apiClientProvider).dio.post<void>(
              '/auth/password/$path',
              data: data,
              cancelToken: cancel);
        }));

class PasswordRecoveryScreen extends ConsumerStatefulWidget {
  const PasswordRecoveryScreen({super.key});
  @override
  ConsumerState<PasswordRecoveryScreen> createState() => _RecoveryState();
}

class _RecoveryState extends ConsumerState<PasswordRecoveryScreen> {
  final _email = TextEditingController(),
      _token = TextEditingController(),
      _password = TextEditingController(),
      _confirm = TextEditingController();
  final _requestForm = GlobalKey<FormState>(),
      _resetForm = GlobalKey<FormState>();
  final _cancel = CancelToken();
  bool _busy = false, _hasCode = false, _done = false;
  String? _message;
  @override
  void dispose() {
    _cancel.cancel();
    for (final field in [_email, _token, _password, _confirm]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _submit(bool reset) async {
    if (_busy ||
        !(reset ? _resetForm : _requestForm).currentState!.validate()) {
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await ref.read(recoveryCallProvider)(
          reset ? 'reset' : 'recovery',
          reset
              ? {
                  'reset_token': _token.text.trim(),
                  'new_password': _password.text
                }
              : {'email': _email.text.trim()},
          _cancel);
      if (!mounted) return;
      if (reset) {
        _token.clear();
        _password.clear();
        _confirm.clear();
        _done = true;
        _message =
            'Contraseña actualizada. Tus sesiones anteriores se cerraron. Inicia sesión con la nueva contraseña.';
      } else {
        _hasCode = true;
        _message =
            'Si el correo tiene una cuenta y el servicio está disponible, recibirás un código. Revisa también spam. Vence en 15 minutos.';
      }
    } catch (e) {
      if (!mounted) return;
      _message = e is ApiException
          ? e.message
          : 'No pudimos completar la solicitud. Revisa tu conexión e inténtalo de nuevo.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Recuperar contraseña')),
        body: SafeArea(
            child: Center(
                child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ActionFeedbackLayout(
            message: _message,
            messageKey: const Key('recovery-message'),
            body: ListView(padding: const EdgeInsets.all(24), children: [
              const Text('Recupera el acceso a tu cuenta',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              const Text(
                  'No compartas el código ni tu contraseña. AgeCare no te pedirá que envíes tus credenciales por chat.'),
              if (!_done) ...[
                if (!_hasCode)
                  Form(
                      key: _requestForm,
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(height: 16),
                            TextFormField(
                                key: const Key('recovery-email'),
                                controller: _email,
                                enabled: !_busy,
                                keyboardType: TextInputType.emailAddress,
                                maxLength: 255,
                                decoration: const InputDecoration(
                                    labelText: 'Correo de tu cuenta'),
                                validator: (v) =>
                                    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                            .hasMatch(v?.trim() ?? '')
                                        ? null
                                        : 'Ingresa un correo válido'),
                            ElevatedButton(
                                key: const Key('recovery-request'),
                                onPressed: _busy ? null : () => _submit(false),
                                child: Text(_busy
                                    ? 'Solicitando…'
                                    : 'Solicitar código')),
                          ])),
                TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                              _hasCode = !_hasCode;
                              _message = null;
                            }),
                    child: Text(_hasCode
                        ? 'Solicitar otro código'
                        : 'Ya tengo un código')),
                if (_hasCode)
                  Form(
                      key: _resetForm,
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                                key: const Key('recovery-token'),
                                controller: _token,
                                enabled: !_busy,
                                obscureText: true,
                                autocorrect: false,
                                enableSuggestions: false,
                                maxLength: 128,
                                decoration: const InputDecoration(
                                    labelText: 'Código del correo'),
                                validator: (v) => RegExp(
                                            r'^[A-Za-z0-9_-]{32,128}$')
                                        .hasMatch(v?.trim() ?? '')
                                    ? null
                                    : 'Copia el código completo del correo'),
                            const SizedBox(height: 12),
                            TextFormField(
                                key: const Key('recovery-password'),
                                controller: _password,
                                enabled: !_busy,
                                obscureText: true,
                                autocorrect: false,
                                enableSuggestions: false,
                                maxLength: 128,
                                autofillHints: const [
                                  AutofillHints.newPassword
                                ],
                                decoration: const InputDecoration(
                                    labelText: 'Nueva contraseña',
                                    helperText:
                                        'Mínimo 8 caracteres, una letra y un número',
                                    helperMaxLines: 3),
                                validator: (v) => v == null ||
                                        v.length < 8 ||
                                        !RegExp('[A-Za-z]').hasMatch(v) ||
                                        !RegExp('[0-9]').hasMatch(v)
                                    ? 'Usa al menos 8 caracteres, una letra y un número'
                                    : null),
                            const SizedBox(height: 12),
                            TextFormField(
                                key: const Key('recovery-confirm'),
                                controller: _confirm,
                                enabled: !_busy,
                                obscureText: true,
                                autocorrect: false,
                                enableSuggestions: false,
                                maxLength: 128,
                                decoration: const InputDecoration(
                                    labelText: 'Confirmación'),
                                validator: (v) => v == _password.text
                                    ? null
                                    : 'Las contraseñas no coinciden'),
                            const Text(
                                'El cambio cerrará todas las sesiones de esta cuenta.'),
                            const SizedBox(height: 12),
                            ElevatedButton(
                                key: const Key('recovery-reset'),
                                onPressed: _busy ? null : () => _submit(true),
                                child: Text(_busy
                                    ? 'Actualizando…'
                                    : 'Guardar nueva contraseña')),
                          ])),
              ],
              TextButton(
                  onPressed: _busy ? null : () => context.go('/login'),
                  child: const Text('Volver a iniciar sesión')),
            ]),
          ),
        ))),
      );
}
