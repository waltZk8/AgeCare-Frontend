import 'dart:async';

import 'package:qr_flutter/qr_flutter.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/api_exception.dart';
import '../auth/presentation/providers/session_provider.dart';
import 'pairing_camera.dart';
import 'pairing_repository.dart';
import 'pairing_widgets.dart';

enum _Step { introduction, camera, keyboard }

class PairingSignInScreen extends ConsumerStatefulWidget {
  const PairingSignInScreen({super.key});

  @override
  ConsumerState<PairingSignInScreen> createState() =>
      _PairingSignInScreenState();
}

class _PairingSignInScreenState extends ConsumerState<PairingSignInScreen> {
  final _digits = TextEditingController();
  final _cancel = CancelToken();
  _Step _step = _Step.introduction;
  bool _busy = false;
  bool _retryCamera = false;
  String? _message;

  @override
  void dispose() {
    _cancel.cancel();
    _digits.dispose();
    super.dispose();
  }

  void _show(_Step step) {
    if (_busy) return;
    setState(() {
      _step = step;
      _message = null;
      _retryCamera = false;
      _digits.clear();
    });
  }

  void _back() {
    if (_step != _Step.introduction) {
      _show(_Step.introduction);
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      GoRouter.maybeOf(context)?.go('/login');
    }
  }

  void _capture(String input) {
    if (!mounted || _step != _Step.camera || _busy || _retryCamera) return;
    final code = readPairingQr(input);
    if (code != null) {
      _redeem(code);
    } else {
      const message =
          'Ese QR no es de AgeCare. Apunta al código de tu familia.';
      if (_message != message) setState(() => _message = message);
    }
  }

  void _submitDigits() {
    if (!isPairingNumericCode(_digits.text)) {
      setState(() => _message = 'Escribe los 12 dígitos del código.');
      return;
    }
    _redeem(_digits.text);
  }

  Future<void> _redeem(String code) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _message = null;
      _retryCamera = _step == _Step.camera;
    });
    try {
      await ref.read(sessionProvider.notifier).redeemPairing(code, _cancel);
      if (!mounted) return;
      _digits.clear();
      GoRouter.maybeOf(context)?.go('/shell');
    } catch (error) {
      if (!mounted) return;
      setState(() => _message = _redeemMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = _step == _Step.keyboard;
    final camera = _step == _Step.camera;
    final canPop = !_busy && _step == _Step.introduction;
    return PopScope(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy && _step != _Step.introduction) _back();
      },
      child: PairingPage(
        key: ValueKey(_step),
        title: keyboard ? 'Escribe tu código' : 'Entra con tu familia',
        onBack: _busy ? null : _back,
        children: [
          PairingCard(children: [
            if (camera) ...[
              Text('Apunta la cámara al código que te muestra tu familia',
                  style: pairingText(context, size: 26, strong: true)),
              const SizedBox(height: 16),
              PairingButton('Prefiero escribir el código',
                  _busy ? null : () => _show(_Step.keyboard)),
              const SizedBox(height: 12),
              if (!_busy && !_retryCamera)
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 400),
                    child: AspectRatio(
                      aspectRatio: 1.25,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: ColoredBox(
                          color: pairingBackground,
                          child: ref.watch(pairingCameraProvider)(
                              context, _capture),
                        ),
                      ),
                    ),
                  ),
                ),
              if (!_busy && _retryCamera)
                PairingButton('Volver a escanear', () => _show(_Step.camera),
                    primary: true),
            ] else if (keyboard) ...[
              const Text('Tu familia puede mostrarte un código de 12 dígitos.'),
              const SizedBox(height: 16),
              const Text('Código de 12 dígitos'),
              const SizedBox(height: 8),
              Semantics(
                label: 'Código de 12 dígitos',
                child: TextField(
                  key: const Key('pairing-code-field'),
                  controller: _digits,
                  enabled: !_busy,
                  autofocus: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _submitDigits(),
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(12),
                  ],
                  style: pairingText(context, size: 24, strong: true),
                ),
              ),
              const SizedBox(height: 16),
              PairingButton('Entrar', _busy ? null : _submitDigits,
                  primary: true),
            ] else ...[
              const _DeviceCode(),
              const Divider(height: 32),
              const Text(
                  'Si tu familia ya tiene un código, puedes usarlo aquí.'),
              const SizedBox(height: 16),
              PairingButton('Abrir cámara', () => _show(_Step.camera)),
            ],
            if (_busy) ...[
              const SizedBox(height: 16),
              const PairingMessage('Entrando a AgeCare…'),
            ],
            if (_message != null) ...[
              const SizedBox(height: 16),
              PairingMessage(_message!),
            ],
            if (!keyboard && !camera) ...[
              const SizedBox(height: 16),
              PairingButton('Prefiero escribir el código',
                  _busy ? null : () => _show(_Step.keyboard)),
            ],
          ]),
        ],
      ),
    );
  }
}

class _DeviceCode extends ConsumerStatefulWidget {
  const _DeviceCode();

  @override
  ConsumerState<_DeviceCode> createState() => _DeviceCodeState();
}

class _DeviceCodeState extends ConsumerState<_DeviceCode>
    with WidgetsBindingObserver {
  final _cancel = CancelToken();
  Timer? _timer;
  DeviceGrant? _grant;
  String? _message;
  bool _polling = false;
  bool _starting = true;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    _foreground = binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
    unawaited(_start());
  }

  Future<void> _start() async {
    setState(() {
      _starting = true;
      _message = null;
    });
    try {
      final grant =
          await ref.read(pairingRepositoryProvider).startDevice(_cancel);
      if (!mounted) return;
      setState(() => _grant = grant);
      _schedule();
    } catch (error) {
      if (mounted) setState(() => _message = _redeemMessage(error));
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _schedule() {
    _timer?.cancel();
    if (_foreground && _grant != null && !_polling) {
      _timer = Timer(const Duration(seconds: 5), _poll);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground) return;
    setState(() => _foreground = foreground);
    _timer?.cancel();
    if (foreground) unawaited(_poll());
  }

  Future<void> _poll() async {
    final grant = _grant;
    if (grant == null || !_foreground || _polling) return;
    if (!ref.read(pairingClockProvider)().isBefore(grant.expiresAt)) {
      _finish('El código venció. Genera uno nuevo.');
      return;
    }
    _polling = true;
    try {
      final result = await ref
          .read(pairingRepositoryProvider)
          .pollDevice(grant.pollToken, _cancel);
      if (!mounted) return;
      switch (result.status) {
        case DeviceStatus.claimed:
          _grant = null;
          await ref
              .read(sessionProvider.notifier)
              .acceptPairing(result.session!, _cancel);
          if (mounted) GoRouter.maybeOf(context)?.go('/shell');
        case DeviceStatus.pending:
          if (_message != null) setState(() => _message = null);
        case DeviceStatus.expired:
          _finish('El código venció. Genera uno nuevo.');
        case DeviceStatus.consumed:
          _finish('Este código ya se utilizó. Genera uno nuevo.');
      }
    } catch (error) {
      if (!mounted) return;
      if (_grant != null &&
          error is ApiException &&
          (error.statusCode == 0 || error.statusCode >= 500)) {
        setState(() => _message = 'Intentando restablecer la conexión…');
      } else {
        _finish(error is ApiException && error.code == 'INVALID_PAIRING'
            ? 'El código dejó de estar disponible. Genera uno nuevo.'
            : _redeemMessage(error));
      }
    } finally {
      _polling = false;
      if (mounted) _schedule();
    }
  }

  void _finish(String message) => setState(() {
        _grant = null;
        _message = message;
      });

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _cancel.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final grant = _grant;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Muestra este QR a tu familia',
          style: pairingText(context, size: 28, strong: true)),
      if (grant != null && _foreground) ...[
        const SizedBox(height: 16),
        Center(
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: AspectRatio(
                    aspectRatio: 1,
                    child: QrImageView(
                        data: grant.link,
                        backgroundColor: Colors.white,
                        padding: const EdgeInsets.all(24),
                        semanticsLabel:
                            'Código QR para que lo escanee tu familia')))),
        const SizedBox(height: 16),
        const Text(
            'Si la cámara falla, tu familia puede ingresar este código en su teléfono.'),
        Text(
            grant.shortCode
                .replaceAllMapped(RegExp(r'.{4}'), (m) => '${m[0]} ')
                .trim(),
            style: pairingText(context, size: 28, strong: true)),
        const PairingMessage('Esperando a tu familia…'),
      ],
      if (_starting) const PairingMessage('Preparando tu código…'),
      if (_message != null) PairingMessage(_message!),
      if (!_starting && grant == null && _message != null)
        PairingButton('Generar un nuevo QR', _start, primary: true),
    ]);
  }
}

String _redeemMessage(Object error) {
  if (error is ApiException) {
    if (error.code == 'PAIRING_DISABLED') {
      return 'El acceso con código no está disponible por ahora.';
    }
    if (error.statusCode == 429) {
      return 'Demasiados intentos, espera unos minutos.';
    }
    if (error.code == 'INVALID_PAIRING') {
      return 'Pide a tu familia que genere un código nuevo.';
    }
    if (error.statusCode == 409) {
      return 'Ya tienes una cuenta con correo. Entra con tu cuenta habitual.';
    }
    if (error.statusCode == 0) {
      return 'Sin conexión. Revisa tu internet y vuelve a intentarlo.';
    }
  }
  return 'No pudimos conectar tu cuenta. Vuelve a intentarlo.';
}
