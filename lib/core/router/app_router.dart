import '../../features/assistant/assistant_screen.dart';
import '../../features/settings/more_screen.dart';
import '../../features/settings/terms_screen.dart';
import '../../features/support/support_screen.dart';
import '../../features/marketplace/market_screen.dart';
import '../../features/notifications/notifications_screen.dart';
import '../../features/auth/presentation/screens/password_recovery_screen.dart';
import '../../features/elder_pairing/family_connect.dart';
import '../../features/elder_pairing/pairing_owner_screen.dart';
import '../../features/elder_pairing/pairing_repository.dart';
import '../../features/elder_pairing/pairing_sign_in.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../config/app_config.dart';
import '../domain/enums.dart';
import '../../features/auth/presentation/providers/session_provider.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/register_screen.dart';
import '../../features/auth/presentation/screens/account_screen.dart';
import '../../features/patients/presentation/screens/create_patient_screen.dart';
import '../../features/shell/presentation/screens/main_shell.dart';
import '../../features/patients/presentation/screens/invitation_screen.dart';
import '../../features/patients/presentation/screens/patient_workspace_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier(0);
  ref.listen(sessionProvider, (previous, next) => refresh.value++);
  final router = GoRouter(
    initialLocation: '/loading',
    refreshListenable: refresh,
    redirect: (context, route) {
      final session = ref.read(sessionProvider);
      final path = route.uri.path;
      if (session.isLoading || session.hasError) {
        return path == '/loading' ? null : '/loading';
      }
      final user = session.valueOrNull;
      if (user == null) {
        return path == '/login' ||
                path == pairingLoginPath ||
                path == '/register' ||
                (AppConfig.hasMobileApiExtensions && path == '/recover')
            ? null
            : '/login';
      }
      if (!user.canUseCircle) return path == '/account' ? null : '/account';
      if (path == familyConnectPath && user.profile != RoleType.family) {
        return '/shell';
      }
      if (path == '/loading' ||
          path == '/login' ||
          path == pairingLoginPath ||
          path == '/register' ||
          (user.isAssisted && path == '/recover')) {
        return '/shell';
      }
      if (path == '/patients/create' && user.profile != RoleType.family) {
        return '/shell';
      }
      if (path == '/marketplace' &&
          ![RoleType.family, RoleType.caregiver].contains(user.profile)) {
        return '/shell';
      }
      return null;
    },
    routes: [
      if (const bool.fromEnvironment('ENABLE_CONSOLE_PILOT'))
        GoRoute(path: '/terms', builder: (_, __) => const TermsScreen()),
      if (const bool.fromEnvironment('ENABLE_CONSOLE_PILOT'))
        GoRoute(path: '/support', builder: (_, __) => const SupportScreen()),
      GoRoute(path: '/marketplace', builder: (_, __) => const MarketScreen()),
      GoRoute(
          path: '/notifications',
          builder: (_, __) => const NotificationsScreen()),
      if (AppConfig.hasMobileApiExtensions)
        GoRoute(
            path: '/recover',
            builder: (_, __) => const PasswordRecoveryScreen()),
      GoRoute(
          path: '/patients/:id/assistant',
          builder: (_, state) => AssistantScreen(
              key: ValueKey('assistant-${state.pathParameters['id']}'),
              patientId: state.pathParameters['id']!)),
      GoRoute(
          path: familyConnectPath,
          builder: (_, __) => Consumer(
              builder: (_, ref, __) => FamilyConnectScreen(
                  key: ValueKey(ref.watch(
                      sessionProvider.select((s) => s.valueOrNull?.id)))))),
      GoRoute(path: '/more', builder: (_, __) => const MoreScreen()),
      GoRoute(
          path: '/settings',
          builder: (_, __) => const MoreScreen(showPreferences: true)),
      GoRoute(
          path: '/loading',
          builder: (previous, next) => const _SessionLoading()),
      GoRoute(path: '/login', builder: (previous, next) => const LoginScreen()),
      GoRoute(
          path: pairingLoginPath,
          builder: (_, __) => const PairingSignInScreen()),
      GoRoute(
          path: '/register',
          builder: (previous, next) => const RegisterScreen()),
      GoRoute(
          path: '/account', builder: (previous, next) => const AccountScreen()),
      GoRoute(
          path: '/patients/create',
          builder: (previous, next) => const CreatePatientScreen()),
      GoRoute(
          path: '/patients/:id/elder-pairing',
          builder: (_, state) =>
              PairingOwnerRoute(patientId: state.pathParameters['id']!)),
      GoRoute(
          path: '/patients/:id',
          builder: (_, state) => PatientWorkspaceScreen(
              initialSection: state.uri.queryParameters['section'],
              key: ValueKey(
                  '${state.pathParameters['id']}-${state.uri.queryParameters['section']}'),
              patientId: state.pathParameters['id']!)),
      GoRoute(
          path: '/invitation',
          builder: (previous, next) => const InvitationScreen()),
      GoRoute(
        path: '/shell',
        builder: (_, state) => MainShell(
          showCircleList: state.uri.queryParameters['circles'] == '1',
        ),
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

class _SessionLoading extends ConsumerWidget {
  const _SessionLoading();

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('Cerrar sesión en este teléfono'),
        content: const Text(
            'Se quitarán los recordatorios de este teléfono. Para volver, inicia sesión o pide a tu familia que te conecte con el QR.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Volver')),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Cerrar sesión')),
        ],
      ),
    );
    if (!context.mounted || confirmed != true) return;
    final session = ref.read(sessionProvider);
    if (!session.hasError || session.isLoading) return;
    try {
      await ref.read(sessionProvider.notifier).logout();
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No pudimos cerrar la sesión en este teléfono.')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final error = session.hasError && !session.isLoading;
    return Scaffold(
        body: SafeArea(
            child: Center(
                child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: error
          ? Column(mainAxisSize: MainAxisSize.min, children: [
              const Text(
                  'No pudimos comprobar tu sesión. Revisa tu conexión y vuelve a intentarlo.'),
              if (const bool.fromEnvironment('MOBILE_QA')) ...[
                const SizedBox(height: 8),
                const Text(
                    'AgeCare QA necesita el servidor de pruebas en este computador. Inícialo y toca Reintentar.'),
              ],
              const SizedBox(height: 16),
              ElevatedButton(
                  onPressed: () => ref.invalidate(sessionProvider),
                  child: const Text('Reintentar')),
              TextButton(
                  onPressed: () => _confirmLogout(context, ref),
                  child: const Text('Cerrar sesión en este teléfono')),
            ])
          : const CircularProgressIndicator(),
    ))));
  }
}
