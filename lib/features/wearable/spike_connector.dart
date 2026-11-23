import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spike_flutter_sdk/spike_flutter_sdk.dart' as spike;
import 'wearable_repository.dart';

abstract interface class SpikeConnector {
  bool get available;
  Future<void> connect(SpikeCredentials credentials);
}

class NoopSpikeConnector implements SpikeConnector {
  const NoopSpikeConnector();
  @override
  bool get available => false;
  @override
  Future<void> connect(SpikeCredentials credentials) =>
      Future.error(UnsupportedError('Conexión móvil no disponible.'));
}

class WearableConnectionError implements Exception {
  final String message;
  const WearableConnectionError(this.message);
}

class RealSpikeConnector implements SpikeConnector {
  const RealSpikeConnector();
  @override
  bool get available => true;
  static const metrics = [
    spike.MetricType.stepsTotal,
    spike.MetricType.heartrate
  ];
  static const denied = WearableConnectionError(
      'Para vincular el reloj, permite leer los pasos y el pulso en los ajustes de salud.');

  @override
  Future<void> connect(SpikeCredentials credentials) async {
    spike.SpikeSDKV3.init();
    try {
      final connection = await spike.SpikeSDKV3.createConnection(
          applicationId: credentials.applicationId,
          signature: credentials.signature,
          endUserId: credentials.endUserId);
      try {
        if (defaultTargetPlatform == TargetPlatform.iOS) {
          await connection.requestPermissionsFromHealthKitAndBackfill(
              metricTypes: metrics, days: 1);
          return;
        }
        final status = await connection.checkHealthConnectAvailability();
        if (status != spike.HealthConnectAvailabilityStatus.installed) {
          throw WearableConnectionError(status ==
                  spike.HealthConnectAvailabilityStatus.updateRequired
              ? 'Actualiza Health Connect y vuelve a vincular el reloj.'
              : 'Instala Health Connect en este teléfono para vincular el reloj.');
        }
        await connection.enableHealthConnectIntegration();
        final permissions =
            await connection.getHealthConnectPermissions(metricTypes: metrics);
        if (permissions.isEmpty ||
            !await connection.requestPermissionsFromHealthConnect(
                permissions: permissions)) {
          throw denied;
        }
        final granted = await connection.getGrantedHealthConnectPermissions();
        if (!permissions.every(granted.contains)) throw denied;
        await connection.backfill(metricTypes: metrics, days: 1);
      } finally {
        await connection.close();
      }
    } on spike.SpikePermissionsNotGrantedException {
      throw denied;
    }
  }
}

final spikeConnectorProvider = Provider<SpikeConnector>((ref) {
  if (const bool.fromEnvironment('SPIKE_FORCE_NOOP') ||
      kIsWeb ||
      ![TargetPlatform.android, TargetPlatform.iOS]
          .contains(defaultTargetPlatform)) {
    return const NoopSpikeConnector();
  }
  return const RealSpikeConnector();
});
