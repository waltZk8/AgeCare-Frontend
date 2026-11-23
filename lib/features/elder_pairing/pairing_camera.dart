import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'pairing_widgets.dart';

typedef PairingCameraBuilder = Widget Function(
    BuildContext context, ValueChanged<String> onCode);

final pairingCameraProvider = Provider<PairingCameraBuilder>(
    (_) => (context, onCode) => _NativePairingCamera(onCode: onCode));

class _NativePairingCamera extends StatelessWidget {
  const _NativePairingCamera({required this.onCode});
  final ValueChanged<String> onCode;

  @override
  Widget build(BuildContext context) => MobileScanner(
        onDetect: (capture) {
          for (final barcode in capture.barcodes) {
            final value = barcode.rawValue;
            if (barcode.format == BarcodeFormat.qrCode && value != null) {
              onCode(value);
              break;
            }
          }
        },
        // Avoid publishing raw platform exceptions or scanned data.
        onDetectError: (_, __) {},
        errorBuilder: (_, error) => PairingCameraProblem(
          permissionDenied:
              error.errorCode == MobileScannerErrorCode.permissionDenied,
        ),
        placeholderBuilder: (_) => const Center(
          child: PairingMessage('Preparando la cámara…'),
        ),
      );
}

class PairingCameraProblem extends StatelessWidget {
  const PairingCameraProblem({required this.permissionDenied, super.key});
  final bool permissionDenied;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topLeft,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: PairingMessage(permissionDenied
              ? 'La cámara está desactivada. Puedes permitirla en los ajustes del dispositivo y volver a abrir la cámara.'
              : 'No pudimos abrir la cámara. Revisa el permiso e inténtalo otra vez.'),
        ),
      );
}
