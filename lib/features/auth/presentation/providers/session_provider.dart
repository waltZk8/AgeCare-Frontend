import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/reminders/mobile_push.dart';
import '../../../elder_pairing/pairing_repository.dart';
import '../providers/auth_providers.dart';
import '../../domain/session_user.dart';
import '../../domain/auth_result_model.dart';
import '../../../controls/data/clinical_file_cache.dart';

final logoutNoticeProvider = StateProvider<String?>((ref) => null);
const assistedSessionNotice =
    'Vuelve a mostrar tu QR para que tu familia te conecte.';
final sessionProvider = AsyncNotifierProvider<SessionController, SessionUser?>(
    SessionController.new);

class SessionController extends AsyncNotifier<SessionUser?> {
  @override
  Future<SessionUser?> build() async {
    final subscription =
        ref.read(apiClientProvider).sessionExpired.listen((code) {
      final wasAssisted = state.valueOrNull?.isAssisted == true;
      unawaited(ref.read(clinicalFileCacheProvider).clear());
      state = const AsyncData(null);
      ref.read(logoutNoticeProvider.notifier).state =
          code == 'SESSION_SUPERSEDED'
              ? 'Tu cuenta se abrió en otro dispositivo'
              : wasAssisted
                  ? assistedSessionNotice
                  : 'Tu sesión terminó. Vuelve a iniciar sesión.';
    });
    ref.onDispose(subscription.cancel);
    return ref.read(authRepositoryProvider).restore();
  }

  Future<void> login(String email, String password) async {
    final user = await ref.read(authRepositoryProvider).login(email, password);
    ref.read(logoutNoticeProvider.notifier).state = null;
    state = AsyncData(user);
  }

  Future<void> redeemPairing(String code, CancelToken cancel) async {
    if (state.valueOrNull != null || state.isLoading) {
      throw StateError('La pantalla de acceso no está disponible.');
    }
    final result =
        await ref.read(pairingRepositoryProvider).redeem(code, cancel);
    await acceptPairing(result, cancel);
  }

  Future<void> acceptPairing(AuthResultModel result, CancelToken cancel) async {
    if (state.valueOrNull != null || state.isLoading || cancel.isCancelled) {
      throw StateError('La pantalla de acceso no está disponible.');
    }
    final user = await ref
        .read(authRepositoryProvider)
        .adoptAssistedSession(result, cancel);
    ref.read(logoutNoticeProvider.notifier).state = null;
    state = AsyncData(user);
  }

  void acceptRegistration(AuthResultModel result, String fullName) {
    state = AsyncData(SessionUser(
        id: result.userId,
        fullName: fullName,
        email: result.email,
        profile: result.profile,
        emailVerified: result.emailVerified));
  }

  Future<void> verifyOnResume() async {
    try {
      await ref.read(authRepositoryProvider).currentUser();
    } catch (_) {
      // The API session listener handles confirmed expiration. Offline keeps the session.
    }
  }

  Future<void> reloadAccount() async {
    state = AsyncData(await ref.read(authRepositoryProvider).currentUser());
  }

  Future<void> logout() async {
    final previous = state;
    final wasAssisted = state.valueOrNull?.isAssisted == true;
    if (previous.hasError) state = const AsyncLoading();
    final bool remote;
    var clean = true;
    try {
      await ref.read(mobilePushProvider).prepareLogout();
      final cleanup = ref.read(clinicalFileCacheProvider).clear();
      remote = await ref.read(authRepositoryProvider).logout();
      clean = await cleanup.timeout(const Duration(seconds: 3),
          onTimeout: () => false);
    } catch (_) {
      if (previous.hasError) state = previous;
      rethrow;
    }
    state = const AsyncData(null);
    ref.read(logoutNoticeProvider.notifier).state = !clean
        ? 'Saliste de la cuenta. No pudimos completar la limpieza de archivos temporales; vuelve a abrir la app para reintentar.'
        : remote
            ? (wasAssisted ? assistedSessionNotice : null)
            : 'Saliste de este dispositivo. No pudimos confirmar el cierre en el servidor; revisa tu conexión.';
  }
}
