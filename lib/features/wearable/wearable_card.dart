import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/network/api_exception.dart';
import 'spike_connector.dart';
import 'wearable_repository.dart';

class WearableCard extends ConsumerStatefulWidget {
  final String patientId;
  final String patientName;
  const WearableCard(
      {required this.patientId, required this.patientName, required super.key});
  @override
  ConsumerState<WearableCard> createState() => _WearableCardState();
}

class _WearableCardState extends ConsumerState<WearableCard> {
  WearableStatus? status;
  String? message, policy;
  bool busy = false;
  WearableRepository get repo =>
      ref.read(wearableRepositoryProvider(widget.patientId));

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run([Future<void> Function()? action]) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      if (action != null) await action();
      if (!mounted) return;
      status = await repo.status();
      if (status?.consent != true) policy = null;
    } catch (e) {
      status = null;
      policy = null;
      message = switch (e) {
        WearableConnectionError(:final message) => message,
        ApiException(statusCode: 0) =>
          'Revisa tu conexión a internet y vuelve a intentarlo.',
        ApiException(code: 'PROVIDER_DISABLED') => 'Próximamente',
        ApiException(code: 'CONSENT_POLICY_NOT_CONFIGURED') =>
          'Función aún no habilitada',
        ApiException(statusCode: 403) =>
          'Tu cuenta ya no tiene permiso para gestionar este reloj.',
        ApiException(statusCode: 409) =>
          'La vinculación cambió. Actualiza el estado para continuar.',
        ApiException(statusCode: 503) =>
          'El servicio del reloj está temporalmente fuera de servicio.',
        _ =>
          'No pudimos confirmar el estado del reloj. Revisa tu conexión y vuelve a consultar.',
      };
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _connect() async {
    final connector = ref.read(spikeConnectorProvider);
    if (!connector.available) return;
    if (status?.state != LinkState.active) await repo.link();
    if (!mounted) return;
    final credentials = await repo.connection();
    if (mounted) await connector.connect(credentials);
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
                    Semantics(
                        header: true,
                        child: const Text('Conectar reloj',
                            style: TextStyle(
                                fontSize: 24, fontWeight: FontWeight.bold))),
                    if (busy) const LinearProgressIndicator(),
                    if (message != null)
                      Semantics(liveRegion: true, child: Text(message!)),
                    if (current != null) ...[
                      Text(switch (current.state) {
                        LinkState.notLinked => 'Sin reloj vinculado',
                        LinkState.pending => 'Pendiente de confirmación',
                        LinkState.active => 'Reloj conectado',
                        LinkState.revoked => 'Vinculación revocada',
                      }),
                      if (!current.consent)
                        const Text(
                            'AgeCare recibirá de Spike los pasos y el pulso de este teléfono. Puedes revocar el consentimiento para detener nuevas lecturas en AgeCare.'),
                      if (available)
                        Text(
                            'Continúa solo si este teléfono recibe los datos del reloj de ${widget.patientName}. Al sincronizar se compartirán con Spike los datos recientes, incluidos los de antes de autorizar.'),
                      if (!available && current.state != LinkState.active)
                        const Text(
                            'Próximamente podrás vincular el reloj desde esta app.'),
                      if (policy != null) Text('Política aceptada: $policy'),
                      if (!current.consent)
                        button(
                            'Autorizar el uso de estos datos',
                            () => _run(() async {
                                  policy = await repo.grant();
                                })),
                      if (available && current.consent)
                        button(
                            switch (current.state) {
                              LinkState.active => 'Sincronizar lecturas',
                              LinkState.pending => 'Retomar vinculación',
                              _ => 'Vincular reloj',
                            },
                            () => _run(_connect)),
                      if (current.consent)
                        button(
                            'Revocar consentimiento', () => _run(repo.revoke)),
                    ],
                    if (!busy)
                      button('Actualizar estado del reloj', () => _run()),
                  ]),
            )));
  }
}
