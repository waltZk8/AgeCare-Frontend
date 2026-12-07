import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/reminders/reminder_service.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/chat/presentation/chat_panel.dart';
import 'package:agecare_app/features/controls/presentation/controls_panel.dart';
import 'package:agecare_app/features/controls/presentation/health_panel.dart';
import 'package:agecare_app/features/medications/medications_panel.dart';
import 'package:agecare_app/features/notifications/notifications_screen.dart';
import 'package:agecare_app/features/patients/domain/patient_model.dart';
import 'package:agecare_app/features/patients/presentation/providers/patients_providers.dart';
import 'package:agecare_app/features/patients/presentation/screens/patient_workspace_screen.dart';
import 'package:agecare_app/features/photos/photos_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'chat_test.dart' show FakeChat;
import 'controls_test.dart' show FakeControls;
import 'medications_test.dart' show MedFake;
import 'photos_test.dart' show PhotosFake, png;
import 'support/reminder_fakes.dart';
import 'vitals_test.dart' show VitalsFake;
import 'package:agecare_app/features/vitals/vitals_panel.dart';
import 'package:agecare_app/features/wearable/wearable_card.dart';
import 'package:agecare_app/features/wearable/wearable_repository.dart';
import 'wearable_card_test.dart' show FakeRepo;

class NavigationSession extends SessionController {
  NavigationSession(this.role);
  final RoleType role;
  @override
  Future<SessionUser?> build() async => SessionUser(
      id: 'qa',
      fullName: 'QA',
      email: 'qa@example.invalid',
      profile: role,
      emailVerified: true);
}

GoRouter workspaceRouter({String section = 'chat'}) => GoRouter(routes: [
      GoRoute(
          path: '/',
          builder: (_, __) => const Scaffold(body: Text('Origen QA'))),
      GoRoute(
          path: '/shell',
          builder: (_, __) => const Scaffold(body: Text('Círculos QA'))),
      for (final view in ['dose-alerts', 'care-notes'])
        GoRoute(
            path: '/patients/:id/$view',
            builder: (_, __) => Scaffold(body: Text('Destino $view QA'))),
      GoRoute(
          path: '/patients/:id',
          builder: (_, state) => PatientWorkspaceScreen(
              patientId: 'qa',
              initialSection: state.uri.queryParameters['section'] ?? section)),
    ]);

Widget workspaceHarness(GoRouter router, RoleType role, {PhotosFake? photos}) {
  final patient = PatientModel(
      id: 'qa', fullName: 'QA', birthDate: DateTime(1950), role: role);
  return ProviderScope(overrides: [
    sessionProvider.overrideWith(() => NavigationSession(role)),
    patientDetailProvider('qa').overrideWith((_) async => patient),
    myPatientsProvider.overrideWith((_) async => [patient]),
    noticesFeedProvider.overrideWith((_) async => {'items': [], 'unread': 0}),
    chatRepositoryProvider.overrideWithValue(FakeChat()),
    controlsRepositoryProvider.overrideWithValue(FakeControls()),
    medicationRepositoryProvider.overrideWithValue(MedFake()),
    vitalsRepositoryProvider.overrideWithValue(VitalsFake()),
    wearableRepositoryProvider.overrideWith((ref, id) => FakeRepo()),
    photoRepositoryProvider.overrideWithValue(photos ?? PhotosFake()),
    photoPickerProvider.overrideWithValue(({destination}) async => png),
    reminderServiceProvider.overrideWith((ref) {
      final service = ReminderService(
          port: FakeReminderPort(),
          store: MemoryReminders(),
          load: (_) async => []);
      ref.onDispose(service.dispose);
      return service;
    }),
  ], child: MaterialApp.router(routerConfig: router));
}

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  for (final role in RoleType.values) {
    testWidgets('solo la persona mayor conecta el reloj: ${role.name}',
        (t) async {
      final router = workspaceRouter(section: 'home');
      addTearDown(router.dispose);
      await t.pumpWidget(workspaceHarness(router, role));
      router.push('/patients/qa');
      await t.pumpAndSettle();
      expect(find.byType(WearableCard),
          role == RoleType.elder ? findsOneWidget : findsNothing);
    });
  }
  for (final role in RoleType.values) {
    testWidgets('Salud ofrece alertas y relevo según rol: ${role.name}',
        (t) async {
      final router = workspaceRouter(section: 'health');
      addTearDown(router.dispose);
      await t.pumpWidget(workspaceHarness(router, role));
      router.push('/patients/qa');
      await t.pumpAndSettle();
      final menu = find.byKey(const Key('health-care-actions'));
      if (role == RoleType.elder) {
        expect(menu, findsNothing);
        return;
      }
      for (final (label, view) in [
        ('Alertas de cuidado', 'dose-alerts'),
        ('Incidentes y relevo', 'care-notes')
      ]) {
        await t.tap(menu);
        await t.pumpAndSettle();
        await t.tap(find.text(label));
        await t.pumpAndSettle();
        expect(find.text('Destino $view QA'), findsOneWidget);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(find.byType(HealthPanel), findsOneWidget);
      }
    });
  }
  for (final role in RoleType.values) {
    testWidgets(
        'Atrás restaura comunicación y luego la ruta anterior: ${role.name}',
        (t) async {
      final router = workspaceRouter();
      addTearDown(router.dispose);
      await t.pumpWidget(workspaceHarness(router, role));
      router.push('/patients/qa');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('circle-tab-more')).hitTestable());
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byType(ChatPanel), findsOneWidget);
      await t.tap(find.byTooltip('Volver').first);
      await t.pumpAndSettle();
      expect(find.text('Origen QA'), findsOneWidget);
    });
  }
  testWidgets('subsecciones de salud participan en Atrás', (t) async {
    final router = workspaceRouter(section: 'health');
    addTearDown(router.dispose);
    await t.pumpWidget(workspaceHarness(router, RoleType.family));
    router.push('/patients/qa');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('health-photos')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('health-controls')));
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byType(PhotosPanel), findsOneWidget);
    expect(find.byType(HealthPanel), findsOneWidget);
  });
  testWidgets(
      'foto seleccionada exige confirmar y cancelar conserva el borrador',
      (t) async {
    final router = workspaceRouter();
    addTearDown(router.dispose);
    await t.pumpWidget(workspaceHarness(router, RoleType.family));
    router.push('/patients/qa');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('communication-photos')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('photos-pick')));
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.tap(find.text('Seguir aquí'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('photos-share')), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tap(find.text('Salir de todos modos'));
    await t.pumpAndSettle();
    expect(find.byType(ChatPanel), findsOneWidget);
  });

  testWidgets('borrador de mensaje requiere confirmar Atrás', (t) async {
    final router = workspaceRouter();
    addTearDown(router.dispose);
    await t.pumpWidget(workspaceHarness(router, RoleType.family));
    router.push('/patients/qa');
    await t.pumpAndSettle();
    await t.enterText(
        find.byKey(const Key('chat-draft')), 'Mensaje sin enviar');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Tienes un mensaje pendiente'), findsOneWidget);
    await t.tap(find.text('Seguir aquí'));
    await t.pumpAndSettle();
    expect(
        t
            .widget<TextField>(find.byKey(const Key('chat-draft')))
            .controller!
            .text,
        'Mensaje sin enviar');
  });
  testWidgets('Atrás cierra editor de control antes de abandonar Salud',
      (t) async {
    final router = workspaceRouter(section: 'health');
    addTearDown(router.dispose);
    await t.pumpWidget(workspaceHarness(router, RoleType.doctor));
    router.push('/patients/qa');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('control-create')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('control-notes')), 'Borrador QA');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Descartar borrador del control'), findsOneWidget);
    await t.tap(find.text('Seguir aquí'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('control-save')), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tap(find.text('Revisar listado'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('controls-list')), findsOneWidget);
    expect(find.byType(HealthPanel), findsOneWidget);
  });
  testWidgets('alternar secciones no duplica indefinidamente el historial',
      (t) async {
    final router = workspaceRouter();
    addTearDown(router.dispose);
    await t.pumpWidget(workspaceHarness(router, RoleType.family));
    router.push('/patients/qa');
    await t.pumpAndSettle();
    for (var i = 0; i < 40; i++) {
      await t.tap(find.byKey(const Key('circle-tab-more')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('circle-tab-chat')));
      await t.pumpAndSettle();
    }
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byType(ChatPanel), findsNothing);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Origen QA'), findsOneWidget);
  });
  testWidgets('acceso directo sin ruta anterior vuelve a círculos', (t) async {
    final router = workspaceRouter(section: 'health');
    addTearDown(router.dispose);
    router.go('/patients/qa');
    await t.pumpWidget(workspaceHarness(router, RoleType.family));
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Círculos QA'), findsOneWidget);
  });
  testWidgets('tomas y plan de medicamentos conservan la subsección anterior',
      (t) async {
    final router = workspaceRouter(section: 'health');
    addTearDown(router.dispose);
    await t.pumpWidget(workspaceHarness(router, RoleType.family));
    router.push('/patients/qa');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('health-medications')));
    await t.pumpAndSettle();
    final doses = find.byKey(const Key('med-doses-tab'));
    await t.ensureVisible(doses);
    await t.tap(doses);
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(t.widget<ChoiceChip>(find.byKey(const Key('med-plan-tab'))).selected,
        isTrue);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byKey(const Key('controls-list')), findsOneWidget);
  });

  testWidgets('Atrás conserva formulario de medicamento hasta confirmar',
      (t) async {
    final router = workspaceRouter(section: 'health');
    addTearDown(router.dispose);
    await t.pumpWidget(workspaceHarness(router, RoleType.family));
    router.push('/patients/qa');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('health-medications')));
    await t.pumpAndSettle();
    final create = find.byKey(const Key('med-create'));
    await t.ensureVisible(create);
    await t.pumpAndSettle();
    await t.tap(create);
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('med-name')), 'Borrador de receta');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Hay cambios sin guardar'), findsOneWidget);
    await t.tap(find.text('Seguir aquí'));
    await t.pumpAndSettle();
    expect(
        t.widget<TextField>(find.byKey(const Key('med-name'))).controller!.text,
        'Borrador de receta');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tap(find.text('Revisar listado'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('med-plan-tab')), findsOneWidget);
  });
  testWidgets(
      'Atrás vuelve del historial de monitoreo a las últimas muestras',
      (t) async {
    final router = workspaceRouter(section: 'health');
    addTearDown(router.dispose);
    await t.pumpWidget(workspaceHarness(router, RoleType.doctor));
    router.push('/patients/qa');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('health-vitals')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('vitals-history')));
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byType(VitalsPanel), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byKey(const Key('controls-list')), findsOneWidget);
  });

  testWidgets(
      'acceso directo cambia sección en la misma instancia y mantiene Atrás',
      (t) async {
    final router = workspaceRouter();
    addTearDown(router.dispose);
    await t.pumpWidget(workspaceHarness(router, RoleType.family));
    router.go('/patients/qa');
    await t.pumpAndSettle();
    router.go('/patients/qa?section=health');
    await t.pumpAndSettle();
    expect(find.byType(HealthPanel), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byType(ChatPanel), findsOneWidget);
  });
  for (final role in RoleType.values) {
    testWidgets(
        'entrada directa anuncia que Flutter maneja Atrás ${role.name}',
        (t) async {
      final router = workspaceRouter();
      addTearDown(router.dispose);
      router.go('/patients/qa');
      final notifications = <bool>[];
      t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
          notifications.add(call.arguments as bool);
        }
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(workspaceHarness(router, role));
      await t.pumpAndSettle();
      expect(notifications, contains(true));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Círculos QA'), findsOneWidget);
    });
  }
  testWidgets('médico tiene Salud y no Agenda ni recuerdos', (t) async {
    final router = workspaceRouter();
    addTearDown(router.dispose);
    await t.pumpWidget(workspaceHarness(router, RoleType.doctor));
    router.push('/patients/qa');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('circle-tab-agenda')), findsNothing);
    expect(find.byKey(const Key('communication-photos')), findsNothing);
    expect(find.byKey(const Key('circle-tab-health')), findsOneWidget);
  });
}
