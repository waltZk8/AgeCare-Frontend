import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/network/api_exception.dart';
import 'spike_connector.dart';
import 'wearable_repository.dart';

class WearableCard extends ConsumerStatefulWidget {
  final String patientId;
  final VoidCallback? onSynchronized;
  final Future<WearableStatus>? initialStatus;
  const WearableCard(
      {required this.patientId,
      required super.key,
      this.onSynchronized,
      this.initialStatus});
  @override
  ConsumerState<WearableCard> createState() => _WearableCardState();
}

class _WearableCardState extends ConsumerState<WearableCard> {
  WearableStatus? status;
  String? message, policy;
  bool busy = false;
  final feedbackKey = GlobalKey();
  WearableRepository get repo =>
      ref.read(wearableRepositoryProvider(widget.patientId));

  @override
  void initState() {
    super.initState();
    _run(initialStatus: widget.initialStatus);
  }

  Future<void> _run(
      {Future<void> Function()? action,
      bool syncing = false,
      Future<WearableStatus>? initialStatus}) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      if (action != null) await action();
      if (!mounted || syncing) return;
      status = await (initialStatus ?? repo.status());
      if (status?.consent != true) policy = null;
    } catch (e) {
      if (!mounted) return;
      if (!syncing ||
          e is ApiException && [401, 403, 409].contains(e.statusCode)) {
        status = null;
        policy = null;
      }
      message = switch (e) {
        WearableConnectionError(:final message) => message,
        ApiException(statusCode: 0) =>
          'Revisa tu conexión a internet y vuelve a intentarlo.',
        ApiException(code: 'PROVIDER_DISABLED') => 'Próximamente',
        ApiException(code: 'CONSENT_POLICY_NOT_CONFIGURED') =>
          'Función aún no habilitada',
        ApiException(statusCode: 401, code: 'SESSION_SUPERSEDED') =>
          'Tu cuenta se abrió en otro dispositivo.',
        ApiException(statusCode: 401) =>
          'Tu sesión venció. Vuelve a iniciar sesión.',
        ApiException(statusCode: 403) =>
          'Tu cuenta ya no tiene permiso para gestionar este reloj.',
        ApiException(statusCode: 409) =>
          'La vinculación cambió. Actualiza el estado para continuar.',
        ApiException(statusCode: 429) =>
          'Espera un minuto antes de volver a sincronizar.',
        ApiException(statusCode: 502) ||
        ApiException(statusCode: 504) =>
          'No pudimos sincronizar las lecturas. Prueba en unos minutos.',
        ApiException(statusCode: 503) =>
          'El servicio del reloj está temporalmente fuera de servicio.',
        _ =>
          'No pudimos confirmar el estado del reloj. Revisa tu conexión y vuelve a consultar.',
      };
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if (syncing && message != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final target = feedbackKey.currentContext;
            if (target != null) Scrollable.ensureVisible(target);
          });
        }
      }
    }
  }

  Future<void> _connect() async {
    final connector = ref.read(spikeConnectorProvider);
    if (!connector.available) return;
    if (status?.state != LinkState.active) {
      await repo.link();
      if (!mounted) return;
      status = status?.withState(LinkState.pending);
    }
    if (!mounted) return;
    final credentials = await repo.connection();
    if (!mounted) return;
    await connector.connect(credentials);
    if (mounted) await _sync();
  }

  Future<void> _sync() async {
    final onSynchronized = widget.onSynchronized;
    final result = await repo.sync();
    onSynchronized?.call();
    if (!mounted) return;
    status = status?.withState(result.status);
    message = switch (result.inserted) {
      0 => 'Todavía no hay lecturas nuevas. Prueba en unos minutos.',
      1 => 'Se guardó 1 lectura nueva.',
      final count => 'Se guardaron $count lecturas nuevas.',
    };
  }

  Widget button(String label, Future<void> Function() action) => OutlinedButton(
        style: OutlinedButton.styleFrom(
            minimumSize: const Size(64, 64),
            textStyle:
                Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 20)),
        onPressed: busy ? null : action,
        child: Text(label, textAlign: TextAlign.center),
      );

  @override
  Widget build(BuildContext context) {
    ref.watch(wearableRepositoryProvider(widget.patientId));
    final available = ref.watch(spikeConnectorProvider).available;
    final current = status;
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(16),
            child: DefaultTextStyle.merge(
              style: const TextStyle(fontSize: 20),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (busy) const LinearProgressIndicator(),
                    if (current != null) ...[
                      Text(switch (current.state) {
                        LinkState.notLinked => 'Sin reloj vinculado',
                        LinkState.pending => 'Pendiente de confirmación',
                        LinkState.active => 'Reloj conectado',
                        LinkState.revoked => 'Vinculación revocada',
                      }),
                      if (!current.consent)
                        const Text(
                            'AgeCare recibirá de Spike tus pasos y tu pulso desde este teléfono y tu círculo podrá verlos. El sueño y el oxígeno requieren autorización aparte. Puedes revocar el consentimiento cuando quieras.'),
                      if (available)
                        const Text(
                            'Continúa solo si tu reloj envía sus datos a este teléfono. Al sincronizar se compartirán con Spike los datos recientes, incluidos los de antes de autorizar.'),
                      if (!available && current.state != LinkState.active)
                        const Text(
                            'Próximamente podrás vincular el reloj desde esta app.'),
                      if (policy != null) Text('Política aceptada: $policy'),
                      if (!current.consent)
                        button(
                            'Autorizar el uso de estos datos',
                            () => _run(action: () async {
                                  policy = await repo.grant();
                                })),
                      if (available && current.consent)
                        button(
                            switch (current.state) {
                              LinkState.active => 'Sincronizar lecturas',
                              LinkState.pending when current.extendedConsent =>
                                'Sincronizar lecturas',
                              LinkState.pending => 'Retomar vinculación',
                              _ => 'Vincular reloj',
                            },
                            () => _run(action: _connect, syncing: true)),
                      if (current.consent &&
                          current.state == LinkState.pending &&
                          !(available && current.extendedConsent))
                        button('Sincronizar lecturas',
                            () => _run(action: _sync, syncing: true)),
                      if (current.extendedPolicyVersion case final version?
                          when current.consent && !current.extendedConsent) ...[
                        const SizedBox(height: 8),
                        const Text(
                            'Si autorizas, AgeCare consultará a Spike tus registros recientes de sueño y oxígeno. Las personas autorizadas de tu círculo podrán verlos. Puedes seguir sincronizando pulso y pasos.'),
                        button(
                            'Autorizar sueño y oxígeno',
                            () => _run(action: () async {
                                  await repo.grantExtended(version);
                                })),
                      ],
                      if (current.extendedConsent)
                        const Text(
                            'Autorizaste sueño y oxígeno. Permite su lectura en los ajustes de salud cuando sincronices.'),
                    ],
                    if (message != null)
                      Semantics(
                          key: feedbackKey,
                          liveRegion: true,
                          child: Text(message!)),
                    if (current?.consent == true)
                      button('Revocar consentimiento',
                          () => _run(action: repo.revoke)),
                    if (!busy)
                      button('Actualizar estado del reloj', () => _run()),
                  ]),
            )));
  }
}
