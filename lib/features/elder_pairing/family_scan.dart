import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'pairing_camera.dart';
import 'pairing_repository.dart';

/// Only validated tablet credentials reach the family workflows.
class FamilyQrCamera extends ConsumerWidget {
  const FamilyQrCamera({required this.onScan, super.key});
  final ValueChanged<String?> onScan;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SizedBox(
      height: 260,
      child: ref.watch(pairingCameraProvider)(context, (raw) {
        if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
          onScan(readDeviceQr(raw));
        }
      }));
}
