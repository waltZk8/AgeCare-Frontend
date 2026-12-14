import '../../features/patients/presentation/providers/patients_providers.dart';
import '../../features/assistant/assistant_screen.dart';
import '../../features/settings/more_screen.dart';
import '../../features/console/console_flags.dart';
import '../../features/settings/terms_screen.dart';
import '../../features/settings/terms_gate.dart';
import '../../features/controls/presentation/documents_screen.dart';
import '../../features/support/support_screen.dart';
import '../../features/medications/dose_alerts_screen.dart';
import '../../features/care_notes/care_notes_screen.dart';
import '../../features/marketplace/market_screen.dart';
import '../../features/marketplace/caregiver_reviews_screen.dart';
import '../../features/notifications/notifications_screen.dart';
import '../../features/notifications/care_alarm_open_screen.dart';
import '../../features/notifications/phone_setup_screen.dart';
import '../../features/notifications/help_response_screen.dart';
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
  ref.listen(termsGateProvider, (previous, next) => refresh.value++);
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
      final terms = ref.read(termsGateProvider);
      if (!canOpenAfterTerms(terms)) {
        return path == '/accept-terms' ? null : '/accept-terms';
      }
      if (path == '/accept-terms') {
        return user.canUseCircle ? '/shell' : '/account';
      }
      if (!user.canUseCircle) return path == '/account' ? null : '/account';
      if (user.profile == RoleType.doctor &&
          route.uri.queryParameters['section'] == 'chat') {
        return route.uri
            .replace(queryParameters: {'section': 'health'}).toString();
      }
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
      final patientId = route.pathParameters['id'];
      if (patientId != null &&
          path.startsWith('/patients/') &&
          ref.read(archivedPatientIdsProvider).contains(patientId)) {
        return '/shell?circles=1';
      }
      final clinical = const {
        'assistant',
        'documents',
        'care-notes',
        'dose-alerts'
      };
      if (patientId != null &&
          path.startsWith('/patients/') &&
          (route.uri.queryParameters['section'] == 'health' ||
              (route.uri.pathSegments.length > 2 &&
                  clinical.contains(route.uri.pathSegments.last)))) {
        final elder = user.profile == RoleType.elder ||
            ref.read(myPatientsProvider).valueOrNull?.any(
                      (patient) =>
                          patient.id == patientId &&
                          patient.role == RoleType.elder,
                    ) ==
                true;
        if (elder) return '/patients/${Uri.encodeComponent(patientId)}';
      }
      if (path == '/patients/create' &&
          (user.profile != RoleType.family ||
              ref.read(myPatientsProvider).valueOrNull?.isNotEmpty == true)) {
        return '/shell';
      }
      if (path.startsWith('/marketplace') &&
          ![RoleType.family, RoleType.caregiver].contains(user.profile)) {
        return '/shell';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/terms', builder: (_, __) => const TermsScreen()),
      GoRoute(
          path: '/accept-terms',
          builder: (_, __) => const TermsScreen(requiredGate: true)),
      if (consoleScreensEnabled)
        GoRoute(path: '/support', builder: (_, __) => const SupportScreen()),
      GoRoute(path: '/marketplace', builder: (_, __) => const MarketScreen()),
      GoRoute(
          path: '/marketplace/caregivers/:id/reviews',
          builder: (_, state) => CaregiverReviewsScreen(
              key: ValueKey('reviews-${state.pathParameters['id']}'),
              caregiverId: state.pathParameters['id']!)),
      GoRoute(
          path: '/notifications',
          builder: (_, __) => const NotificationsScreen()),
      GoRoute(
          path: '/phone-notices',
          builder: (_, route) => PhoneSetupScreen(
              initialPatient: route.uri.queryParameters['circle'])),
      GoRoute(
          path: '/help/respond/:id',
          builder: (_, route) => HelpResponseScreen(
              alert: route.pathParameters['id']!,
              patient: route.uri.queryParameters['circle'])),
      GoRoute(
          path: '/reminder/open/:id',
          builder: (_, route) =>
              CareAlarmOpenScreen(route.pathParameters['id']!)),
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
          path: '/patients/:id/documents',
          builder: (_, state) => DocumentsScreen(
              key: ValueKey('documents-${state.pathParameters['id']}'),
              patient: state.pathParameters['id']!)),
      GoRoute(
          path: '/patients/:id/care-notes',
          builder: (_, state) => CareNotesScreen(
              key: ValueKey('care-notes-${state.pathParameters['id']}'),
              patientId: state.pathParameters['id']!)),
      GoRoute(
          path: '/patients/:id/dose-alerts',
          builder: (_, state) => DoseAlertsScreen(
              key: ValueKey('dose-alerts-${state.pathParameters['id']}'),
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
