import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/core_providers.dart';
import '../../core/utils/request_id.dart';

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
  Timer? _cutoff, _helpDelay;
  bool _sounding = true, _sending = false, _dialFailed = false;
  bool _alarmUnavailable = false, _delayed = false;
  int _accepted = 0;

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
    if (_sending || _accepted > 0) return;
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
        _accepted = accepted;
        _sending = false;
      });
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
    final status = _sending
        ? _delayed
            ? 'El aviso aún no se confirma. Si es urgente, llama al 131.'
            : 'Enviando el aviso a tu círculo…'
        : _accepted > 0
            ? 'Aviso aceptado para $_accepted ${_accepted == 1 ? "equipo" : "equipos"}. Todavía no sabemos si alguien lo vio.'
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
                  const SizedBox(height: 12),
                  const Text('AgeCare no es un servicio de emergencias.'),
                  if (!_sending && _accepted == 0)
                    TextButton(
                        onPressed: _send,
                        child: const Text('Reintentar aviso')),
                  TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Preparar un mensaje en Familia'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
