import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/core_providers.dart';
import '../../core/reminders/incoming_help.dart';
import '../../core/utils/request_id.dart';
import 'call_actions.dart';

abstract interface class HelpAlarmPort {
  Future<bool> start();
  Future<void> stop();
  Future<bool> dial();
}

class AndroidHelpAlarm implements HelpAlarmPort {
  static const _channel = MethodChannel('cl.agecare.app/help_alarm');
  bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<bool> start() async =>
      _supported && (await _channel.invokeMethod<bool>('start') ?? false);

  @override
  Future<void> stop() async {
    if (_supported) await _channel.invokeMethod<void>('stop');
  }

  @override
  Future<bool> dial() async =>
      _supported && (await _channel.invokeMethod<bool>('dial') ?? false);
}

final helpAlarmPortProvider =
    Provider<HelpAlarmPort>((_) => AndroidHelpAlarm());

typedef SendHelp = Future<int> Function(String patientId, String clientId);
const _helpSendLimit = Duration(seconds: 20);
final sendHelpProvider =
    Provider<SendHelp>((ref) => (patientId, clientId) async {
          final cancel = CancelToken();
          final cutoff = Timer(_helpSendLimit, cancel.cancel);
          try {
            final response = await ref
                .read(apiClientProvider)
                .dio
                .post<Map<String, dynamic>>('/patients/$patientId/help-alerts',
                    data: {'client_id': clientId}, cancelToken: cancel);
            return response.data?['devices_accepted'] as int? ?? 0;
          } finally {
            cutoff.cancel();
          }
        });

typedef CheckHelp = Future<HelpState?> Function(
    String patientId, String clientId);
final checkHelpProvider = Provider<CheckHelp>((ref) => (patient, id) async {
      final api = ref.read(apiClientProvider).dio;
      try {
        final response = await withHelpTimeout((cancel) =>
            api.get<Map<String, dynamic>>(
                '/patients/$patient/help-alerts/mine/$id',
                cancelToken: cancel));
        return HelpState.fromJson(response.data!);
      } on DioException catch (error) {
        if (error.response?.statusCode == 404) return null;
        rethrow;
      }
    });

final cancelHelpProvider = Provider<CheckHelp>((ref) => (patient, id) async {
      final api = ref.read(apiClientProvider).dio;
      final response = await withHelpTimeout((cancel) =>
          api.post<Map<String, dynamic>>(
              '/patients/$patient/help-alerts/mine/$id/cancel',
              cancelToken: cancel));
      return HelpState.fromJson(response.data!);
    });

class HelpAlarmScreen extends ConsumerStatefulWidget {
  const HelpAlarmScreen({super.key, required this.patientId});
  final String patientId;

  @override
  ConsumerState<HelpAlarmScreen> createState() => _HelpAlarmScreenState();
}

class _HelpAlarmScreenState extends ConsumerState<HelpAlarmScreen> {
  static const _duration = Duration(minutes: 1);
  final _clientId = newRequestId();
  late final HelpAlarmPort _alarm;
  Timer? _cutoff, _helpDelay, _poll, _pollLimit, _pollSlowdown;
  bool _sounding = true, _sending = false, _dialFailed = false;
  bool _alarmUnavailable = false, _delayed = false;
  int _accepted = 0;
  HelpState? _state;
  bool _checking = false, _cancelling = false, _pollEnded = false;
  String? _cancelError;
  DateTime? _responseUntil;

  @override
  void initState() {
    super.initState();
    _alarm = ref.read(helpAlarmPortProvider);
    unawaited(_start());
    unawaited(_send());
  }

  Future<void> _start() async {
    _cutoff = Timer(_duration, _stop);
    bool started;
    try {
      started = await _alarm.start();
    } catch (_) {
      started = false;
    }
    if (!mounted || !_sounding) {
      await _silence();
    } else if (!started) {
      _cutoff?.cancel();
      setState(() {
        _sounding = false;
        _alarmUnavailable = true;
      });
    }
  }

  Future<void> _send() async {
    if (_sending || _accepted > 0 || _terminal) return;
    setState(() {
      _sending = true;
      _delayed = false;
    });
    _helpDelay = Timer(const Duration(seconds: 10), () {
      if (mounted) setState(() => _delayed = true);
    });
    var accepted = 0;
    try {
      accepted = await ref
          .read(sendHelpProvider)(widget.patientId, _clientId)
          .timeout(_helpSendLimit);
    } catch (_) {
      // El estado se mantiene como no confirmado.
    } finally {
      _helpDelay?.cancel();
    }
    if (mounted) {
      setState(() {
        if (_state?.state == 'expired' && _state?.devices == 0) {
          _state = null;
        }
        if (accepted > _accepted) _accepted = accepted;
        _sending = false;
      });
      if (_poll == null || _pollEnded || accepted > 0) {
        _startPolling(_responseUntil);
      }
    }
  }

  bool get _terminal =>
      _state?.state == 'attended' ||
      _state?.state == 'cancelled' ||
      (_state?.state == 'expired' && (_accepted > 0 || _state!.devices > 0));

  void _startPolling(DateTime? deadline) {
    _poll?.cancel();
    _pollLimit?.cancel();
    _pollSlowdown?.cancel();
    _pollEnded = false;
    var remaining =
        deadline?.difference(DateTime.now()) ?? const Duration(minutes: 15);
    if (remaining.isNegative) remaining = Duration.zero;
    if (remaining > const Duration(minutes: 15)) {
      remaining = const Duration(minutes: 15);
    }
    final fastFor = remaining - const Duration(minutes: 13);
    _poll = Timer.periodic(
        fastFor > Duration.zero
            ? const Duration(seconds: 4)
            : const Duration(seconds: 30),
        (_) => _check());
    if (fastFor > Duration.zero) {
      _pollSlowdown = Timer(fastFor, () {
        _poll?.cancel();
        _poll = Timer.periodic(const Duration(seconds: 30), (_) => _check());
      });
    }
    _pollLimit = Timer(remaining, () {
      _poll?.cancel();
      _pollSlowdown?.cancel();
      if (mounted) setState(() => _pollEnded = true);
    });
    unawaited(_check());
  }

  void _applyState(HelpState state) {
    // A GET started before a successful retry can still report zero devices.
    if (_accepted > 0 &&
        state.devices == 0 &&
        (state.state == 'pending' || state.state == 'expired')) {
      return;
    }
    final reschedule = state.devices > 0 &&
        (_accepted == 0 ||
            (state.responseUntil != null &&
                state.responseUntil != _responseUntil));
    setState(() {
      _state = state;
      if (state.devices > _accepted) _accepted = state.devices;
      if (state.devices > 0) {
        _responseUntil = state.responseUntil ?? _responseUntil;
      }
    });
    if (_terminal) {
      _poll?.cancel();
      _pollLimit?.cancel();
      _pollSlowdown?.cancel();
    } else if (reschedule) {
      _startPolling(_responseUntil);
    }
  }

  Future<void> _check() async {
    if (_checking || _cancelling || _terminal || _pollEnded) return;
    _checking = true;
    try {
      final state =
          await ref.read(checkHelpProvider)(widget.patientId, _clientId);
      if (mounted && !_terminal && !_pollEnded) {
        // A first 404 can also follow a lost POST. Keep polling so a retry can register.
        if (state != null) _applyState(state);
      }
    } catch (_) {
      // A transient failure leaves the last confirmed state intact.
    } finally {
      _checking = false;
    }
  }

  Future<void> _cancel() async {
    setState(() {
      _cancelling = true;
      _cancelError = null;
    });
    try {
      final state =
          await ref.read(cancelHelpProvider)(widget.patientId, _clientId);
      if (mounted && state != null) _applyState(state);
    } catch (_) {
      if (mounted) {
        setState(() =>
            _cancelError = 'No pudimos confirmar la cancelación. Reintenta.');
      }
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  Future<void> _silence() async {
    try {
      await _alarm.stop();
    } catch (_) {
      // El límite nativo sigue activo si falla el canal.
    }
  }

  void _stop() {
    _cutoff?.cancel();
    if (_sounding && mounted) setState(() => _sounding = false);
    unawaited(_silence());
  }

  @override
  void dispose() {
    _cutoff?.cancel();
    _helpDelay?.cancel();
    _poll?.cancel();
    _pollLimit?.cancel();
    _pollSlowdown?.cancel();
    unawaited(_silence());
    super.dispose();
  }

  Future<void> _dial() async {
    _stop();
    var opened = false;
    try {
      opened = await _alarm.dial();
    } catch (_) {}
    if (mounted) setState(() => _dialFailed = !opened);
  }

  @override
  Widget build(BuildContext context) {
    final status = _state?.state == 'attended'
        ? '${_state?.name ?? "Alguien de tu círculo"} va a atender.'
        : _state?.state == 'cancelled'
            ? 'El pedido fue cancelado.'
            : _state?.state == 'expired' && _terminal
                ? 'El pedido venció sin respuesta confirmada. Si es urgente, llama al 131.'
                : _sending
                    ? _delayed
                        ? 'El aviso aún no se confirma. Si es urgente, llama al 131.'
                        : 'Enviando el aviso a tu círculo…'
                    : _accepted > 0
                        ? 'Aviso aceptado para $_accepted ${_accepted == 1 ? "equipo" : "equipos"}. Todavía no sabemos si alguien lo vio.'
                        : _state != null
                            ? 'El servicio registró el pedido. Ningún equipo está confirmado. Llama a tu familia o al 131.'
                            : 'No pudimos confirmar el aviso. Llama a tu familia o al 131.';
    final buttons = FilledButton.styleFrom(
      minimumSize: const Size(0, 60),
      textStyle:
          Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 20),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Necesito ayuda')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton.icon(
                    style: buttons,
                    onPressed: _dial,
                    icon: const Icon(Icons.call_outlined),
                    label: const Text('Llamar al 131'),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    style: buttons,
                    onPressed: _sounding ? _stop : null,
                    icon: const Icon(Icons.volume_off_outlined),
                    label: const Text('Detener alarma'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_alarmUnavailable)
                    const Text('La alarma del teléfono no está disponible.'),
                  if (_dialFailed)
                    const Text(
                        'No pudimos abrir el marcador. Marca el 131 en el teléfono.'),
                  Semantics(liveRegion: true, child: Text(status)),
                  if (_pollEnded && !_terminal && _state != null)
                    const Text('Terminó la consulta automática del pedido.'),
                  if (_cancelError != null) Text(_cancelError!),
                  const SizedBox(height: 12),
                  const Text('AgeCare no es un servicio de emergencias.'),
                  if (!_sending && _accepted == 0 && !_terminal)
                    TextButton(
                        onPressed: _send,
                        child: const Text('Reintentar aviso')),
                  if (_state?.state == 'pending')
                    TextButton(
                        onPressed: _cancelling ? null : _cancel,
                        child: Text(
                            _cancelling ? 'Cancelando…' : 'Cancelar pedido')),
                  TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Preparar un mensaje en Familia'),
                  ),
                  CallActions(patient: widget.patientId, beforeDial: _stop),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
