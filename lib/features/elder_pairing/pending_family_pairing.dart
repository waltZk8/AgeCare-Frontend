import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/presentation/providers/session_provider.dart';
import 'pairing_repository.dart';

const expiredNotice =
    'Este QR venció o ya se usó. Pídele a tu familiar que muestre uno nuevo.';

enum FamilyQrState { none, pending, expired }

final pendingFamilyProvider =
    NotifierProvider.autoDispose<PendingFamilyPairing, FamilyQrState>(
        PendingFamilyPairing.new);

class PendingFamilyPairing extends AutoDisposeNotifier<FamilyQrState> {
  String? _code;
  DateTime? _scannedAt;
  Timer? _timer;

  @override
  FamilyQrState build() {
    ref.watch(sessionProvider.select((session) => session.valueOrNull?.id));
    _code = null;
    _scannedAt = null;
    ref.onDispose(() => _timer?.cancel());
    return FamilyQrState.none;
  }

  void remember(String code) {
    _timer?.cancel();
    _code = code;
    _scannedAt = ref.read(pairingClockProvider)();
    _timer = Timer(const Duration(minutes: 15), expire);
    state = FamilyQrState.pending;
  }

  String? currentCode() {
    final start = _scannedAt;
    if (start != null &&
        !ref
            .read(pairingClockProvider)()
            .isBefore(start.add(const Duration(minutes: 15)))) {
      expire();
    }
    return _code;
  }

  void expire() => _reset(FamilyQrState.expired);
  void clear() => _reset(FamilyQrState.none);

  void _reset(FamilyQrState next) {
    _timer?.cancel();
    _code = null;
    _scannedAt = null;
    state = next;
  }
}
