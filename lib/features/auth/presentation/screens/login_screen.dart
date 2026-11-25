import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/network/api_exception.dart';
import '../../../elder_pairing/pairing_repository.dart';
import '../../../elder_pairing/pairing_widgets.dart';
import '../providers/session_provider.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false, _hidden = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_form.currentState!.validate() || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(sessionProvider.notifier)
          .login(_email.text, _password.text);
      if (mounted) context.go('/shell');
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is ApiException
              ? error.message
              : 'No pudimos iniciar sesión. Intenta nuevamente.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final notice = ref.watch(logoutNoticeProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final background = SectionTone.circle.background(context);
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(backgroundColor: background, title: const Text('AgeCare')),
      body: SafeArea(
          child: Center(
              child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: AutofillGroup(
              child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        child: Card(
                          color: dark
                              ? AppColors.brandSoft
                              : SectionTone.circle.tint(context),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 24, vertical: 10),
                            child: Image.asset(
                              'assets/mobile/agecare-logo-transparente.png',
                              height: 88,
                              semanticLabel: 'AgeCare',
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text('Bienvenido a AgeCare',
                          style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: 8),
                      const Text(
                          'Entra con tu cuenta para coordinar el cuidado con tu círculo.'),
                      const SizedBox(height: 24),
                      if (notice != null &&
                          notice != assistedSessionNotice) ...[
                        Semantics(liveRegion: true, child: Text(notice)),
                        const SizedBox(height: 12)
                      ],
                      Card(
                        color: SectionTone.health.tint(context),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Semantics(
                                liveRegion: notice == assistedSessionNotice,
                                child: Text(
                                  notice == assistedSessionNotice
                                      ? assistedSessionNotice
                                      : 'Muestra un QR en esta pantalla para que tu familia lo escanee.',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyLarge
                                      ?.copyWith(fontSize: 20, height: 1.25),
                                ),
                              ),
                              const SizedBox(height: 12),
                              PairingButton(
                                'Soy adulto mayor: entrar con código QR',
                                _busy
                                    ? null
                                    : () => context.push(pairingLoginPath),
                                primary: true,
                                key: const Key('login-pairing'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      TextFormField(
                          key: const Key('login-email'),
                          controller: _email,
                          enabled: !_busy,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.username],
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                              labelText: 'Correo electrónico'),
                          validator: (v) =>
                              RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                      .hasMatch(v?.trim() ?? '')
                                  ? null
                                  : 'Ingresa un correo válido'),
                      const SizedBox(height: 16),
                      TextFormField(
                          key: const Key('login-password'),
                          controller: _password,
                          enabled: !_busy,
                          obscureText: _hidden,
                          autofillHints: const [AutofillHints.password],
                          onFieldSubmitted: (_) => _login(),
                          decoration: InputDecoration(
                              labelText: 'Contraseña',
                              suffixIcon: IconButton(
                                  tooltip: _hidden
                                      ? 'Mostrar contraseña'
                                      : 'Ocultar contraseña',
                                  onPressed: () =>
                                      setState(() => _hidden = !_hidden),
                                  icon: Icon(_hidden
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined))),
                          validator: (v) => v == null || v.isEmpty
                              ? 'Escribe tu contraseña'
                              : null),
                      const SizedBox(height: 16),
                      if (_error != null) ...[
                        Text(_error!,
                            key: const Key('login-error'),
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                        const SizedBox(height: 12)
                      ],
                      ElevatedButton(
                          key: const Key('login-submit'),
                          onPressed: _busy ? null : _login,
                          child: Text(_busy ? 'Entrando…' : 'Iniciar sesión')),
                      const SizedBox(height: 12),
                      OutlinedButton(
                          onPressed:
                              _busy ? null : () => context.go('/register'),
                          child: const Text('Crear una cuenta')),
                      if (AppConfig.hasMobileApiExtensions &&
                          notice != assistedSessionNotice) ...[
                        const SizedBox(height: 20),
                        TextButton(
                            key: const Key('password-recovery'),
                            onPressed:
                                _busy ? null : () => context.push('/recover'),
                            child: const Text('Recuperar contraseña')),
                      ],
                    ],
                  ))),
        ),
      ))),
    );
  }
}
