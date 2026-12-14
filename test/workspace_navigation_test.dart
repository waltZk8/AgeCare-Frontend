import 'package:agecare_app/core/router/app_router.dart';
import 'package:agecare_app/features/settings/terms_gate.dart';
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
import 'package:agecare_app/features/patients/presentation/screens/circle_overview.dart';
import 'package:agecare_app/features/photos/photos_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
  NavigationSession(this.role, [this.activeRole]);
  final RoleType role;
  final StateProvider<RoleType>? activeRole;
  @override
  Future<SessionUser?> build() async => SessionUser(
      id: 'qa',
      fullName: 'QA',
      email: 'qa@example.invalid',
      profile: activeRole == null ? role : ref.watch(activeRole!),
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
              patientId: state.pathParameters['id']!,
              initialSection: state.uri.queryParameters['section'] ?? section)),
    ]);

Widget workspaceHarness(GoRouter? router, RoleType role,
    {PhotosFake? photos,
    List<PatientModel>? patients,
    double? scale,
    StateProvider<RoleType>? activeRole}) {
  final circles = patients ??
      [
        PatientModel(
            id: 'qa', fullName: 'QA', birthDate: DateTime(1950), role: role)
      ];
  return ProviderScope(
      overrides: [
        sessionProvider.overrideWith(() => NavigationSession(role, activeRole)),
        termsGateProvider.overrideWithValue(
            const AsyncData<TermsDecision>((pending: false, data: null))),
        for (final patient in circles) ...[
          patientDetailProvider(patient.id).overrideWith((_) async => patient),
          circleOverviewProvider(patient.id).overrideWith((_) async => {}),
          circleVitalsPreviewProvider(patient.id)
              .overrideWith((_) async => {'items': []}),
        ],
        myPatientsProvider.overrideWith((_) async => circles),
        noticesFeedProvider
            .overrideWith((_) async => {'items': [], 'unread': 0}),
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
      ],
      child: Consumer(
          builder: (context, ref, _) => MaterialApp.router(
                routerConfig: router ?? ref.watch(routerProvider),
                builder: scale == null
                    ? null
                    : (context, child) => MediaQuery(
                        data: MediaQuery.of(context)
                            .copyWith(textScaler: TextScaler.linear(scale)),
                        child: child!),
              )));
}

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  const firstPatientName = 'Elena Martínez de Prueba';
  const secondPatientName = 'Camila de Prueba';
  final doctorPatients = [
    for (final (id, name) in [
      ('qa', firstPatientName),
      ('qa-2', secondPatientName)
    ])
      PatientModel(
          id: id,
          fullName: name,
          birthDate: DateTime(1950),
          role: RoleType.doctor)
  ];
  final switcher = find.byKey(const Key('workspace-patient-switcher'));
  final patientName = find.byKey(const Key('workspace-patient-name'));

  for (final size in [const Size(360, 740), const Size(780, 360)]) {
    testWidgets('el médico identifica a su paciente al 200 % en $size',
        (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final router = workspaceRouter(section: 'home');
      addTearDown(router.dispose);
      await t.pumpWidget(workspaceHarness(router, RoleType.doctor,
          patients: doctorPatients, scale: 2));
      router.push('/patients/qa');
      await t.pumpAndSettle();
      for (final inHealth in [false, true]) {
        if (inHealth) {
          await t.tap(find.byKey(const Key('circle-tab-health')).hitTestable());
          await t.pumpAndSettle();
        }
        expect(t.widget<Text>(patientName).data, firstPatientName);
        expect(t.renderObject<RenderParagraph>(patientName).didExceedMaxLines,
            isFalse);
        expect(find.byType(AppBar), findsOneWidget);
        expect(t.getRect(patientName).bottom,
            lessThanOrEqualTo(t.getRect(find.byType(AppBar)).bottom));
        expect(switcher.hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
      }
    });
  }

  testWidgets('el médico cambia de paciente solo tras confirmar el borrador',
      (t) async {
    final router = workspaceRouter(section: 'health');
    addTearDown(router.dispose);
    await t.pumpWidget(
        workspaceHarness(router, RoleType.doctor, patients: doctorPatients));
    router.push('/patients/qa');
    await t.pumpAndSettle();
    final create = find.byKey(const Key('control-create'));
    final controls = find.byKey(const Key('controls-list'));
    await t.scrollUntilVisible(create, 100,
        scrollable: find
            .descendant(of: controls, matching: find.byType(Scrollable))
            .first);
    await t.tap(create.hitTestable());
    await t.pumpAndSettle();
    final draft = find.byKey(const Key('control-notes'));
    await t.enterText(draft, 'Borrador ficticio');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();

    for (final confirm in [false, true]) {
      await t.tap(switcher.hitTestable());
      await t.pumpAndSettle();
      await t.tap(find.text(secondPatientName).hitTestable());
      await t.pumpAndSettle();
      expect(find.text('Hay cambios sin guardar'), findsOneWidget);
      await t.tap(find.text(confirm ? 'Salir de todos modos' : 'Seguir aquí'));
      await t.pumpAndSettle();
      if (!confirm) {
        expect(t.widget<TextFormField>(draft).controller!.text,
            'Borrador ficticio');
        expect(t.widget<Text>(patientName).data, firstPatientName);
      }
    }
    expect(router.routeInformationProvider.value.uri.path, '/patients/qa-2');
    expect(t.widget<Text>(patientName).data, secondPatientName);
    expect(draft, findsNothing);
    expect(t.takeException(), isNull);
  });

  for (final role in RoleType.values) {
    testWidgets('solo la persona mayor conecta el reloj: ${role.name}',
        (t) async {
      final router = workspaceRouter(section: 'home');
      addTearDown(router.dispose);
      await t.pumpWidget(workspaceHarness(router, role));
      router.push('/patients/qa');
      await t.pumpAndSettle();
      final watch = find.byKey(const Key('elder-smart-watch'));
      expect(watch, role == RoleType.elder ? findsOneWidget : findsNothing);
      expect(find.byType(WearableCard), findsNothing);
    });
  }
  testWidgets('cambiar de círculo cierra los datos del reloj anterior',
      (t) async {
    final router = workspaceRouter(section: 'home');
    addTearDown(router.dispose);
    await t.pumpWidget(workspaceHarness(router, RoleType.elder, patients: [
      for (final id in ['qa', 'qa-2'])
        PatientModel(
            id: id, fullName: id, birthDate: null, role: RoleType.elder),
    ]));
    router.go('/patients/qa');
    await t.pumpAndSettle();
    final watch = find.byKey(const Key('elder-smart-watch'));
    await Scrollable.ensureVisible(t.element(watch), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(watch.hitTestable());
    await t.pumpAndSettle();
    expect(t.widget<WearableCard>(find.byType(WearableCard)).patientId, 'qa');
    router.go('/patients/qa-2');
    await t.pumpAndSettle();
    expect(find.byType(WearableCard), findsNothing);
    expect(watch, findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('reloj a 320 dp y 200 % cierra su pantalla al cambiar el perfil',
      (t) async {
    await t.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final role = StateProvider((_) => RoleType.elder);
    final router = workspaceRouter(section: 'home');
    addTearDown(router.dispose);
    await t.pumpWidget(
        workspaceHarness(router, RoleType.elder, scale: 2, activeRole: role));
    router.go('/patients/qa');
    await t.pumpAndSettle();
    final watch = find.byKey(const Key('elder-smart-watch'));
    final access = ProviderScope.containerOf(t.element(watch), listen: false);
    expect(t.getSize(watch).height, greaterThanOrEqualTo(64));
    await Scrollable.ensureVisible(t.element(watch), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(watch.hitTestable());
    await t.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Reloj inteligente'), findsOneWidget);
    expect(find.byType(BackButton).hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
    access.read(role.notifier).state = RoleType.family;
    await t.pumpAndSettle();
    expect(find.byType(WearableCard), findsNothing);
    expect(t.takeException(), isNull);
  });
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
        'Atrás restaura la sección habilitada y luego la ruta anterior: ${role.name}',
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
      if (role == RoleType.doctor) {
        expect(find.byType(ChatPanel), findsNothing);
        expect(find.byKey(const Key('circle-tab-chat')), findsNothing);
        expect(find.byType(VitalsPanel), findsOneWidget);
      } else {
        expect(find.byType(ChatPanel), findsOneWidget);
      }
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
    final medications = find.byType(MedicationsPanel);
    // The primary action must be reachable as soon as the plan opens.
    expect(create.hitTestable(), findsOneWidget);
    await t.tap(create.hitTestable());
    await t.pumpAndSettle();
    final name = find.byKey(const Key('med-name'));
    await t.scrollUntilVisible(name, 100,
        scrollable: find
            .descendant(of: medications, matching: find.byType(Scrollable))
            .first);
    await t.pumpAndSettle();
    expect(name.hitTestable(), findsOneWidget);
    await t.enterText(name, 'Borrador de receta');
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
  testWidgets('Atrás vuelve del historial de monitoreo a las últimas muestras',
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

  testWidgets('un enlace Salud del adulto mayor vuelve a Inicio sin montarla',
      (t) async {
    final router = workspaceRouter(section: 'home');
    addTearDown(router.dispose);
    await t.pumpWidget(workspaceHarness(router, RoleType.elder));
    router.push('/patients/qa?section=health');
    await t.pumpAndSettle();
    expect(find.text('Mis signos'), findsOneWidget);
    expect(find.byType(HealthPanel, skipOffstage: false), findsNothing);
    expect(find.text('Mis cuidados'), findsNothing);
    await t.tap(find.byKey(const Key('circle-tab-chat')).hitTestable());
    await t.pumpAndSettle();
    router.go('/patients/qa?section=home');
    await t.pumpAndSettle();
    router.go('/patients/qa?section=health');
    await t.pumpAndSettle();
    expect(find.text('Mis signos'), findsOneWidget);
    expect(find.byType(HealthPanel, skipOffstage: false), findsNothing);
  });

  testWidgets(
      'el router devuelve al mayor a Inicio desde rutas clínicas directas',
      (t) async {
    await t.pumpWidget(workspaceHarness(null, RoleType.elder));
    final ref = ProviderScope.containerOf(t.element(find.byType(MaterialApp)));
    final router = ref.read(routerProvider);
    await t.pumpAndSettle();
    for (final suffix in [
      '?section=health',
      '/documents',
      '/dose-alerts',
      '/care-notes',
      '/assistant'
    ]) {
      router.go('/patients/qa$suffix');
      await t.pumpAndSettle();
      expect(
          router.routeInformationProvider.value.uri.toString(), '/patients/qa');
      expect(find.text('Mis signos'), findsOneWidget);
      expect(find.byType(HealthPanel, skipOffstage: false), findsNothing);
    }
  });
  testWidgets(
      'un cambio de perfil a mayor descarta la navegación anterior a Salud',
      (t) async {
    final role = StateProvider<RoleType>((_) => RoleType.family);
    final router = workspaceRouter(section: 'home');
    addTearDown(router.dispose);
    await t.pumpWidget(
        workspaceHarness(router, RoleType.family, activeRole: role));
    router.push('/patients/qa?section=health');
    await t.pumpAndSettle();
    expect(find.byType(HealthPanel), findsOneWidget);
    final box = ProviderScope.containerOf(t.element(find.byType(MaterialApp)));
    box.read(role.notifier).state = RoleType.elder;
    await t.pumpAndSettle();
    expect(find.text('Mis signos'), findsOneWidget);
    expect(find.byType(HealthPanel, skipOffstage: false), findsNothing);
    box.read(role.notifier).state = RoleType.family;
    await t.pumpAndSettle();
    expect(find.byType(HealthPanel, skipOffstage: false), findsNothing);
  });
  for (final role in RoleType.values) {
    testWidgets('entrada directa anuncia que Flutter maneja Atrás ${role.name}',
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
  testWidgets('el enlace antiguo de chat del médico abre Salud sin chat',
      (t) async {
    final router = workspaceRouter();
    addTearDown(router.dispose);
    await t.pumpWidget(workspaceHarness(router, RoleType.doctor));
    router.push('/patients/qa');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('circle-tab-agenda')), findsNothing);
    expect(find.byKey(const Key('communication-photos')), findsNothing);
    expect(find.byKey(const Key('circle-tab-chat')), findsNothing);
    expect(find.byType(ChatPanel), findsNothing);
    expect(find.byType(VitalsPanel), findsOneWidget);
    expect(find.byKey(const Key('circle-tab-health')), findsOneWidget);
  });
}
