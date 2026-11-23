import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/domain/enums.dart';
import '../../core/network/api_exception.dart';
import '../auth/presentation/providers/session_provider.dart';
import '../patients/presentation/providers/patients_providers.dart';
import 'pairing_camera.dart';
import 'pairing_repository.dart';
import 'pairing_widgets.dart';

final pairingClipboardProvider = Provider<Future<void> Function(String)>(
    (_) => (code) => Clipboard.setData(ClipboardData(text: code)));

class PairingOwnerRoute extends ConsumerWidget {
  const PairingOwnerRoute({required this.patientId, super.key});
  final String patientId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).valueOrNull;
    final circles = ref.watch(myPatientsProvider);
    final patient = circles.valueOrNull
        ?.where(
            (p) => p.id == patientId && p.isOwner && p.role == RoleType.family)
        .firstOrNull;
    if (patient != null && user?.profile == RoleType.family) {
      return PairingOwnerScreen(
        key: ValueKey((user!.id, patientId)),
        patientId: patientId,
        patientName: patient.fullName,
      );
    }
    return PairingPage(
      title: 'Conectar al adulto mayor',
      onBack: () => Navigator.maybePop(context),
      children: [
        PairingCard(children: [
          PairingMessage(circles.isLoading
              ? 'Comprobando tu acceso…'
              : circles.hasError
                  ? _ownerMessage(circles.error!)
                  : 'Solo el familiar responsable de este círculo puede generar un código.'),
          if (circles.hasError)
            PairingButton(
                'Reintentar', () => ref.invalidate(myPatientsProvider)),
        ]),
      ],
    );
  }
}

class PairingOwnerScreen extends ConsumerStatefulWidget {
  const PairingOwnerScreen({
    required this.patientId,
    required this.patientName,
    super.key,
  });
  final String patientId;
  final String patientName;

  @override
  ConsumerState<PairingOwnerScreen> createState() => _PairingOwnerScreenState();
}

class _PairingOwnerScreenState extends ConsumerState<PairingOwnerScreen>
    with WidgetsBindingObserver {
  final _cancel = CancelToken();
  late final _repository = ref.read(pairingRepositoryProvider);
  late final _now = ref.read(pairingClockProvider);
  Timer? _clock;
  ModalRoute<Object?>? _route;
  PairingIssued? _issued;
  PairingStatus _status = PairingStatus.none;
  bool _claiming = false;
  bool _ready = false;
  bool _working = true;
  bool _polling = false;
  bool _foreground = true;
  bool _hasElder = false;
  bool _knownAssisted = false;
  bool _pollFailed = false;
  int _revision = 0;
  int _ticks = 0;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    _foreground = binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
    _timer();
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    setState(() {
      _foreground = foreground;
      _expireLocalCode();
    });
    _timer();
    if (foreground) unawaited(_poll());
  }

  void _timer() {
    _clock?.cancel();
    _ticks = 0;
    if (!_foreground) return;
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_route?.isCurrent == false) return;
      if (_issued != null) setState(_expireLocalCode);
      if (++_ticks % 5 == 0) unawaited(_poll());
    });
  }

  void _expireLocalCode() {
    final issued = _issued;
    if (issued != null && !_now().isBefore(issued.expiresAt)) {
      _issued = null;
      _status = PairingStatus.expired;
    }
  }

  Future<void> _load() async {
    try {
      final current = await _repository.current(widget.patientId, _cancel);
      final hasElder = await _repository.hasElder(widget.patientId, _cancel);
      if (!mounted) return;
      setState(() {
        _ready = true;
        _apply(current, hasElder);
      });
    } catch (error) {
      if (mounted) setState(() => _setError(error));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  void _apply(PairingCurrent current, bool hasElder) {
    _hasElder = hasElder;
    _knownAssisted = hasElder &&
        (_knownAssisted || current.status == PairingStatus.redeemed);
    _status = current.status == PairingStatus.redeemed && !hasElder
        ? PairingStatus.none
        : current.status;
    if (_status != PairingStatus.pending ||
        _issued?.expiresAt != current.expiresAt) {
      _issued = null;
    }
    _expireLocalCode();
  }

  void _remember(PairingIssued issue) {
    _issued = issue;
    _status = PairingStatus.pending;
    _expireLocalCode();
  }

  Future<void> _poll() async {
    if (!_foreground ||
        _claiming ||
        !_ready ||
        _working ||
        _polling ||
        _route?.isCurrent == false) {
      return;
    }
    _polling = true;
    final revision = _revision;
    try {
      final current = await _repository.current(widget.patientId, _cancel);
      final hasElder = current.status == PairingStatus.redeemed ||
              current.status == PairingStatus.none
          ? await _repository.hasElder(widget.patientId, _cancel)
          : _hasElder;
      if (!mounted || revision != _revision) return;
      setState(() {
        final justRedeemed = current.status == PairingStatus.redeemed &&
            hasElder &&
            _status != PairingStatus.redeemed;
        if (_pollFailed) {
          _error = null;
          _pollFailed = false;
        }
        _apply(current, hasElder);
        if (justRedeemed) {
          _notice = '¡Listo! ${widget.patientName} ya está conectado';
        }
      });
    } catch (error) {
      if (mounted && revision == _revision) {
        setState(() {
          _pollFailed = true;
          _setError(error);
        });
      }
    } finally {
      _polling = false;
    }
  }

  void _setError(Object error) {
    _error = _ownerMessage(error);
    if (error is ApiException && [403, 404].contains(error.statusCode)) {
      _issued = null;
      _ready = false;
    }
  }

  Future<void> _change(Future<void> Function() work) async {
    if (_working) return;
    setState(() {
      _working = true;
      _revision++;
      _error = null;
      _pollFailed = false;
      _notice = null;
    });
    try {
      await work();
    } catch (error) {
      if (mounted) setState(() => _setError(error));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _generate() => _change(() async {
        final issued = await _repository.create(widget.patientId, _cancel);
        if (mounted) setState(() => _remember(issued));
      });

  Future<void> _cancelCode() => _change(() async {
        await _repository.cancel(widget.patientId, _cancel);
        if (!mounted) return;
        setState(() {
          _issued = null;
          _status = PairingStatus.none;
          _notice = 'Cancelaste el código.';
        });
      });

  Future<void> _remove() async {
    final confirmed = await showDialog<bool>(
      context: context,
      animationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text('¿Quitar al adulto mayor?',
            style: pairingText(context, size: 28, strong: true)),
        content: Text(
            'Confirma que tu familiar entra con QR. AgeCare cerrará la sesión de quien tiene el rol Adulto mayor y quitará su acceso a este círculo.',
            style: pairingText(context)),
        scrollable: true,
        actionsOverflowButtonSpacing: 8,
        actions: [
          PairingButton('Volver', () => Navigator.pop(context, false)),
          PairingButton('Quitar acceso', () => Navigator.pop(context, true),
              primary: true),
        ],
      ),
    );
    if (confirmed != true || !mounted || !_knownAssisted) return;
    await _change(() async {
      await _repository.removeElder(widget.patientId, _cancel);
      if (!mounted) return;
      setState(() {
        _issued = null;
        _status = PairingStatus.none;
        _hasElder = false;
        _knownAssisted = false;
        _notice = 'Se cerró el acceso del adulto mayor a este círculo.';
      });
    });
  }

  Future<void> _copy(PairingIssued issued) async {
    if (!_now().isBefore(issued.expiresAt) || issued != _issued) return;
    try {
      await ref.read(pairingClipboardProvider)(issued.shortCode);
      if (mounted) setState(() => _notice = 'Código copiado.');
    } catch (_) {
      if (mounted) setState(() => _notice = 'No pudimos copiar el código.');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    _cancel.cancel();
    _issued = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_claiming) {
      return _ClaimScreen(
          patientId: widget.patientId,
          patientName: widget.patientName,
          onClose: (claimed) {
            setState(() {
              _claiming = false;
              if (claimed) {
                _hasElder = true;
                _knownAssisted = true;
                _issued = null;
                _status = PairingStatus.none;
                _notice = 'Vinculación confirmada para ${widget.patientName}.';
              }
            });
          });
    }
    final issued = _foreground && !_working ? _issued : null;
    final canCancel =
        _status == PairingStatus.pending || _status == PairingStatus.expired;
    final reconnect = _knownAssisted && !canCancel;
    return PairingPage(
      title: 'Conectar al adulto mayor',
      onBack: () => Navigator.maybePop(context),
      maxWidth: 960,
      children: [
        if (_ready && !_working) ...[
          if (_hasElder)
            const PairingMessage(
                'Si el adulto mayor ya entra con QR, vincular otra tablet cerrará su sesión anterior.'),
          PairingButton(
              'Escanear al adulto mayor',
              () => setState(() {
                    _revision++;
                    _claiming = true;
                    _error = null;
                  }),
              primary: true),
          const SizedBox(height: 12),
        ],
        if (issued != null) ...[
          _OwnerCode(
            key: ValueKey(issued.id),
            issue: issued,
            remaining: issued.expiresAt.difference(_now()),
            onCopy: () => _copy(issued),
          ),
          const SizedBox(height: 12),
        ],
        PairingCard(children: [
          Text(widget.patientName,
              style: pairingText(context, size: 26, strong: true)),
          const SizedBox(height: 10),
          if (_working)
            const PairingMessage('Preparando la conexión…')
          else if (!_ready && _error != null)
            PairingButton('Reintentar', () => _change(_load), primary: true)
          else ...[
            PairingMessage(switch ((_status, _hasElder, _knownAssisted)) {
              (PairingStatus.pending, _, _) when issued != null =>
                'Esperando a que tu familiar entre a AgeCare.',
              (PairingStatus.pending, _, _) =>
                'Hay un código activo. Genera otro si no puedes ver el anterior.',
              (PairingStatus.expired, _, _) =>
                'Este código venció. Puedes generar otro.',
              (_, true, true) => 'Ya está conectado',
              (_, true, false) =>
                'Ya hay un adulto mayor en este círculo. Si entró con QR, puedes conectarlo de nuevo.',
              _ => 'Genera un código para conectar a tu familiar.',
            }),
            const SizedBox(height: 12),
            PairingButton(
                reconnect
                    ? 'Conectar de nuevo (nuevo QR)'
                    : (canCancel ? 'Generar otro código' : 'Generar código'),
                _generate,
                primary: issued == null),
            if (canCancel) ...[
              const SizedBox(height: 8),
              PairingButton('Cancelar código', _cancelCode),
            ],
            if (_knownAssisted) ...[
              const SizedBox(height: 8),
              PairingButton('Quitar al adulto mayor', _remove),
            ],
          ],
          if (_notice != null) ...[
            const SizedBox(height: 12),
            PairingMessage(_notice!),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            PairingMessage(_error!),
          ],
        ]),
      ],
    );
  }
}

class _OwnerCode extends StatefulWidget {
  const _OwnerCode({
    required this.issue,
    required this.remaining,
    required this.onCopy,
    super.key,
  });
  final PairingIssued issue;
  final Duration remaining;
  final VoidCallback onCopy;

  @override
  State<_OwnerCode> createState() => _OwnerCodeState();
}

class _OwnerCodeState extends State<_OwnerCode> {
  late final _qr = QrCode.fromData(
      data: widget.issue.link, errorCorrectLevel: QrErrorCorrectLevel.M);

  @override
  Widget build(BuildContext context) {
    final seconds =
        math.max(0, (widget.remaining.inMilliseconds + 999) ~/ 1000);
    final minutes = seconds ~/ 60;
    final tail = seconds % 60;
    return PairingCard(children: [
      const Text('Muestra este QR o el código de 12 dígitos a tu familiar.'),
      const SizedBox(height: 12),
      LayoutBuilder(builder: (context, constraints) {
        final wide = constraints.maxWidth >= 680;
        final preview = Center(
          child: Semantics(
            image: true,
            label: 'Código QR para entrar a AgeCare',
            child: QrImageView.withQr(
              qr: _qr,
              size: math.min(wide ? 280.0 : 320.0, constraints.maxWidth),
              padding: const EdgeInsets.all(32),
              backgroundColor: Colors.white,
            ),
          ),
        );
        final numbers = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Código para escribir'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                for (final group in widget.issue.groupedCode.split(' '))
                  Text(group,
                      style: pairingText(context, size: 24, strong: true)),
              ],
            ),
            const SizedBox(height: 8),
            Semantics(
              label: 'Vence en $minutes minutos y $tail segundos',
              excludeSemantics: true,
              child:
                  Text('Vence en $minutes:${tail.toString().padLeft(2, '0')}'),
            ),
            const SizedBox(height: 12),
            PairingButton('Copiar código', widget.onCopy),
          ],
        );
        return wide
            ? Row(children: [
                preview,
                const SizedBox(width: 16),
                Expanded(child: numbers)
              ])
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [preview, numbers]);
      }),
    ]);
  }
}

class _ClaimScreen extends ConsumerStatefulWidget {
  const _ClaimScreen(
      {required this.patientId,
      required this.patientName,
      required this.onClose});
  final String patientId;
  final String patientName;
  final ValueChanged<bool> onClose;

  @override
  ConsumerState<_ClaimScreen> createState() => _ClaimScreenState();
}

class _ClaimScreenState extends ConsumerState<_ClaimScreen> {
  final _digits = TextEditingController();
  final _cancel = CancelToken();
  bool _manual = false;
  bool _busy = false;
  String? _error;

  Future<void> _claim(String? code) async {
    if (!mounted || _busy || _error != null && !_manual) return;
    if (code == null || (_manual && !isPairingNumericCode(code))) {
      setState(() => _error = _manual
          ? 'Escribe los 12 dígitos.'
          : 'Escanea el QR que muestra la tablet del adulto mayor.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(pairingRepositoryProvider)
          .claimDevice(widget.patientId, code, _cancel);
      if (mounted) widget.onClose(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error is ApiException && error.code == 'INVALID_PAIRING'
            ? 'Código inválido o vencido. Revisa el código de la tablet.'
            : error is ApiException && error.statusCode == 409
                ? 'El círculo ya tiene un adulto mayor con cuenta propia.'
                : _ownerMessage(error);
      });
    }
  }

  @override
  void dispose() {
    _cancel.cancel();
    _digits.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !_busy) widget.onClose(false);
        },
        child: PairingPage(
            title: 'Conectar a ${widget.patientName}',
            onBack: _busy ? null : () => widget.onClose(false),
            children: [
              PairingCard(children: [
                if (_busy)
                  const PairingMessage('Vinculando la tablet…')
                else ...[
                  if (_manual) ...[
                    TextField(
                        controller: _digits,
                        autofocus: true,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Código de la tablet'),
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(12)
                        ],
                        onSubmitted: (_) => _claim(_digits.text)),
                    PairingButton('Vincular tablet', () => _claim(_digits.text),
                        primary: true),
                  ] else ...[
                    const Text('Apunta al QR de la tablet del adulto mayor.'),
                    if (_error == null)
                      SizedBox(
                          height: 260,
                          child: ref.watch(pairingCameraProvider)(
                              context, (raw) => _claim(readDeviceQr(raw)))),
                    if (_error != null)
                      PairingButton('Volver a escanear',
                          () => setState(() => _error = null)),
                  ],
                  PairingButton(
                      _manual
                          ? 'Usar cámara'
                          : 'Escribir el código de la tablet',
                      () => setState(() {
                            _manual = !_manual;
                            _error = null;
                          })),
                ],
                if (_error != null) PairingMessage(_error!),
              ])
            ]),
      );
}

String _ownerMessage(Object error) {
  if (error is ApiException) {
    if (error.code == 'PAIRING_DISABLED') {
      return 'La conexión con código no está disponible por ahora.';
    }
    if (error.statusCode == 0) {
      return 'Sin conexión. Revisa tu internet y vuelve a intentarlo.';
    }
    if (error.statusCode == 429) {
      return 'Ya generaste cinco códigos en una hora. Espera un poco antes de generar otro.';
    }
    if (error.statusCode == 403 || error.statusCode == 404) {
      return 'No tienes acceso para conectar a este adulto mayor.';
    }
  }
  return 'No pudimos completar la acción. Vuelve a intentarlo.';
}
