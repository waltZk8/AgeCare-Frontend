import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/core_providers.dart';
import '../providers/auth_providers.dart';
import '../../domain/session_user.dart';
import '../../domain/auth_result_model.dart';

final logoutNoticeProvider = StateProvider<String?>((ref) => null);
final sessionProvider = AsyncNotifierProvider<SessionController, SessionUser?>(
    SessionController.new);

class SessionController extends AsyncNotifier<SessionUser?> {
  @override
  Future<SessionUser?> build() async {
    final subscription = ref.read(apiClientProvider).sessionExpired.listen((_) {
      state = const AsyncData(null);
      ref.read(logoutNoticeProvider.notifier).state =
          'Tu sesión terminó. Vuelve a iniciar sesión.';
    });
    ref.onDispose(subscription.cancel);
    return ref.read(authRepositoryProvider).restore();
  }

  Future<void> login(String email, String password) async {
    final user = await ref.read(authRepositoryProvider).login(email, password);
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

  Future<void> reloadAccount() async {
    state = AsyncData(await ref.read(authRepositoryProvider).currentUser());
  }

  Future<void> logout() async {
    final remote = await ref.read(authRepositoryProvider).logout();
    state = const AsyncData(null);
    ref.read(logoutNoticeProvider.notifier).state = remote
        ? null
        : 'Saliste de este dispositivo. No pudimos confirmar el cierre en el servidor; revisa tu conexión.';
  }
}
