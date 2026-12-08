import '../../core/theme/action_feedback_layout.dart';
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers/core_providers.dart';
import '../../core/reminders/incoming_help.dart';
import 'call_actions.dart';

final readHelpProvider =
    Provider<Future<HelpState> Function(String)>((ref) => (id) async {
          final response = await withHelpTimeout((cancel) => ref
              .read(apiClientProvider)
              .dio
              .get<Map<String, dynamic>>('/help-alerts/$id',
                  cancelToken: cancel));
          return HelpState.fromJson(response.data!);
        });

final attendHelpProvider =
    Provider<Future<HelpState> Function(String)>((ref) => (id) async {
          final api = ref.read(apiClientProvider).dio;
          final response = await withHelpTimeout((cancel) =>
              api.post<Map<String, dynamic>>('/help-alerts/$id/attend',
                  cancelToken: cancel));
          return HelpState.fromJson(response.data!);
        });

class HelpResponseScreen extends ConsumerStatefulWidget {
  const HelpResponseScreen({super.key, required this.alert, this.patient});
  final String alert;
  final String? patient;

  @override
  ConsumerState<HelpResponseScreen> createState() => _HelpResponseState();
}

class _HelpResponseState extends ConsumerState<HelpResponseScreen> {
  bool _busy = false, _loading = false, _unavailable = false;
  HelpState? _state;
  String? _patient;
  String? _message;

  @override
  void initState() {
    super.initState();
    _patient = widget.patient;
    _load();
  }

  void _apply(HelpState result) {
    setState(() {
      _state = result;
      _patient = result.patient ?? _patient;
      _unavailable = false;
      _message = switch (result.state) {
        'attended' when result.byMe => 'Tu respuesta quedó registrada.',
        'attended' => '${result.name ?? "Otra persona"} va a atender.',
        'cancelled' => 'El pedido fue cancelado.',
        'expired' => 'El pedido ya venció.',
        _ => result.canRespond
            ? 'Este pedido sigue pendiente de respuesta.'
            : 'El pedido está registrado, sin envío confirmado. Puedes abrir los mensajes del círculo.',
      };
    });
    if (result.state != 'pending') {
      unawaited(
          AndroidIncomingHelp.resolve(widget.alert).catchError((Object _) {}));
    }
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      if (_patient == null) {
        try {
          _patient = await AndroidIncomingHelp.patient(widget.alert);
        } catch (_) {
          // The authenticated server lookup remains available.
        }
      }
      final result = await ref.read(readHelpProvider)(widget.alert);
      if (mounted) _apply(result);
    } on DioException catch (error) {
      if (mounted) {
        setState(() {
          _unavailable = [403, 404].contains(error.response?.statusCode);
          _message = _unavailable
              ? 'Este pedido ya no está disponible para tu cuenta.'
              : 'No pudimos consultar el pedido. Revisa tu conexión y reintenta.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'No pudimos consultar el pedido. Reintenta.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openCircle() async {
    if (_patient == null) await _load();
    if (!mounted) return;
    final patient = _patient;
    if (patient != null && RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(patient)) {
      context.go('/patients/$patient?section=chat');
    } else {
      setState(() =>
          _message = 'Conéctate para comprobar el círculo de este pedido.');
    }
  }

  Future<void> _attend() async {
    if (_state?.state != 'pending' || _state?.canRespond != true) return;
    setState(() => _busy = true);
    try {
      final result = await ref.read(attendHelpProvider)(widget.alert);
      if (mounted) _apply(result);
    } on DioException catch (error) {
      if (mounted) {
        setState(() {
          _unavailable = [403, 404].contains(error.response?.statusCode);
          _message = _unavailable
              ? 'Este pedido ya no está disponible para tu cuenta.'
              : 'No pudimos confirmar tu respuesta. Revisa tu conexión y reintenta.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
            () => _message = 'No pudimos confirmar tu respuesta. Reintenta.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Pedido de ayuda')),
        body: SafeArea(
            child: ActionFeedbackLayout(
                message: _message,
                body: ListView(padding: const EdgeInsets.all(24), children: [
                  if (_state?.simulation == true)
                    const Text(
                        'SIMULACIÓN de caída. No hay un dispositivo real validado.'),
                  if (_loading) const Text('Consultando el pedido…'),
                  if (_state == null && !_loading && !_unavailable)
                    OutlinedButton(
                        onPressed: _load,
                        child: const Text('Reintentar consulta')),
                  if (!_loading &&
                      !_unavailable &&
                      _state?.state == 'pending' &&
                      _state?.canRespond == true)
                    FilledButton(
                        onPressed: _busy ? null : _attend,
                        child: Text(_busy ? 'Confirmando…' : 'Voy a atender')),
                  OutlinedButton(
                      onPressed: _loading || _busy ? null : _openCircle,
                      child: const Text('Abrir mensajes del círculo')),
                  const Text('AgeCare no es un servicio de emergencias.'),
                  const SizedBox(height: 8),
                  CallActions(key: ValueKey(_patient), patient: _patient),
                ]))),
      );
}
