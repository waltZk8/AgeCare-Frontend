import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/theme/app_theme.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/news/news_screen.dart';
import 'package:agecare_app/features/notifications/notifications_screen.dart';
import 'package:agecare_app/features/patients/domain/patient_model.dart';
import 'package:agecare_app/features/patients/presentation/providers/patients_providers.dart';
import 'package:agecare_app/features/patients/presentation/screens/patient_workspace_screen.dart';
import 'package:agecare_app/features/patients/presentation/screens/circle_overview.dart';
import 'package:agecare_app/features/patients/presentation/screens/elder_home.dart';
import 'package:agecare_app/features/wearable/wearable_repository.dart';
import 'wearable_card_test.dart' show FakeRepo;
import 'package:agecare_app/main.dart' show MinimumTextScaler;

const _navigationScales = [1.0, 1.15, 1.3, 2.0];

class _MenuSession extends SessionController {
  _MenuSession(this.profile);

  final RoleType profile;

  @override
  Future<SessionUser?> build() async => SessionUser(
        id: 'qa-user',
        fullName: 'Elena QA',
        email: 'qa@example.invalid',
        profile: profile,
        emailVerified: true,
      );
}

class _NoVoice implements NewsSpeaker {
  @override
  Future<bool> initialize() async => false;

  @override
  Future<void> pause() async {}

  @override
  Future<void> speak(String text) async {}

  @override
  Future<void> stop() async {}
}

Future<void> _showWorkspace(WidgetTester t, RoleType profile, double scale,
    {double? appScale}) async {
  final patient = PatientModel(
      id: 'qa', fullName: 'Elena QA', birthDate: DateTime(1950), role: profile);
  final systemScaler = TextScaler.linear(scale);
  await t.pumpWidget(ProviderScope(
    overrides: [
      sessionProvider.overrideWith(() => _MenuSession(profile)),
      patientDetailProvider('qa').overrideWith((_) async => patient),
      myPatientsProvider.overrideWith((_) async => [patient]),
      circleOverviewProvider('qa').overrideWith((_) async => {}),
      circleVitalsPreviewProvider('qa')
          .overrideWith((_) async => {'items': []}),
      noticesFeedProvider.overrideWith((_) async => {'items': [], 'unread': 0}),
      newsFeedProvider.overrideWith((_) async => []),
      newsSpeakerProvider.overrideWithValue(_NoVoice()),
      wearableRepositoryProvider.overrideWith((ref, id) => FakeRepo()),
    ],
    child: MaterialApp(
      theme: AppTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
            textScaler: appScale == null
                ? systemScaler
                : MinimumTextScaler(systemScaler, appScale)),
        child: child!,
      ),
      home: const PatientWorkspaceScreen(patientId: 'qa'),
    ),
  ));
  await t.pumpAndSettle();
}

void _expectVisibleNavigationLabels(WidgetTester t, List<String> labels) {
  final bar = find.byType(NavigationBar);
  expect(t.widget<NavigationBar>(bar).labelBehavior,
      NavigationDestinationLabelBehavior.alwaysShow);
  final destinations =
      find.descendant(of: bar, matching: find.byType(NavigationDestination));
  final barRect = t.getRect(bar);
  expect(
      t
          .widgetList<NavigationDestination>(destinations)
          .map((item) => item.label),
      labels);
  for (var index = 0; index < labels.length; index++) {
    final label = labels[index];
    final destination = destinations.at(index);
    expect(t.getSize(destination).width, greaterThanOrEqualTo(48));
    expect(t.getSize(destination).height, greaterThanOrEqualTo(48));
    expect(destination.hitTestable(), findsOneWidget);
    final rect = t.getRect(destination);
    expect(rect.left, closeTo(barRect.left + index * rect.width, 1));
    expect(rect.width * labels.length, closeTo(barRect.width, 1));
    expect(find.descendant(of: destination, matching: find.byTooltip(label)),
        findsOneWidget);
    final text = find.descendant(of: destination, matching: find.text(label));
    final paragraph = t.renderObject<RenderParagraph>(text);
    expect(paragraph.text.style!.fontSize, greaterThan(11.5));
    expect(paragraph.didExceedMaxLines, isFalse);
    final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: label.length));
    expect(boxes, isNotEmpty, reason: label);
    expect(boxes.map((box) => box.top).toSet(), hasLength(1), reason: label);
    expect(paragraph.getMaxIntrinsicWidth(double.infinity),
        lessThanOrEqualTo(t.getSize(destination).width),
        reason: 'La etiqueta completa $label debe caber en su destino');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader('NunitoSans')
      ..addFont(rootBundle.load('assets/fonts/NunitoSans.ttf'));
    await font.load();
  });

  for (final size in [
    const Size(360, 740),
    const Size(800, 1280),
    const Size(1280, 800)
  ]) {
    for (final scale in (size.width == 360 ? _navigationScales : [1.0, 2.0])) {
      testWidgets('Adulto mayor tiene seis destinos en $size a escala $scale',
          (t) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        await _showWorkspace(t, RoleType.elder, scale);
        final bar = find.byType(NavigationBar);
        const labels = [
          'Inicio',
          'Familia',
          'Fotos',
          'Juegos',
          'Noticias',
          'Más'
        ];
        expect(t.widget<NavigationBar>(bar).selectedIndex, 0);
        _expectVisibleNavigationLabels(t, labels);

        await t.tap(find.byKey(const Key('circle-tab-news')));
        await t.pumpAndSettle();
        expect(find.byType(NewsScreen), findsOneWidget);
        expect(t.widget<NavigationBar>(bar).selectedIndex, 4);
        expect(
            MediaQuery.textScalerOf(t.element(find.byType(NewsScreen)))
                .scale(20),
            20 * scale);
        await t.tap(find.byKey(const Key('circle-tab-record')));
        await t.pumpAndSettle();
        expect(find.byType(NewsScreen), findsNothing);
        expect(t.widget<NavigationBar>(bar).selectedIndex, 0);

        if (size.width == 360 && scale == 2) {
          await t.scrollUntilVisible(find.byKey(const Key('elder-news')), 120);
          await t.tap(find.byKey(const Key('elder-news')));
          await t.pumpAndSettle();
          expect(t.widget<NavigationBar>(bar).selectedIndex, 4);
        }
        expect(t.takeException(), isNull);
      });
    }
  }

  for (final profile in [
    RoleType.family,
    RoleType.caregiver,
    RoleType.doctor
  ]) {
    testWidgets('$profile muestra los destinos habilitados para su rol',
        (t) async {
      await _showWorkspace(t, profile, 1);
      final bar = find.byType(NavigationBar);
      final destinations = t.widget<NavigationBar>(bar).destinations;
      expect(destinations, hasLength(profile == RoleType.doctor ? 4 : 5));
      if (profile == RoleType.doctor) {
        _expectVisibleNavigationLabels(
            t, const ['Inicio', 'Círculo', 'Salud', 'Más']);
        expect(find.byKey(const Key('circle-tab-chat')), findsNothing);
      }
      expect(find.byKey(const Key('circle-tab-news')), findsNothing);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('Familiar muestra resumen autorizado y monitoreo como simulación',
      (t) async {
    await t.pumpWidget(ProviderScope(
      overrides: [
        circleOverviewProvider('qa').overrideWith((_) async => {
              'date': '2026-11-07',
              'doses': [
                {
                  'time': '09:00',
                  'name': 'Ejemplo QA',
                  'dose': 'Dosis de prueba'
                }
              ],
            }),
        circleVitalsPreviewProvider('qa').overrideWith((_) async => {
              'items': [
                {'type': 'heart_rate', 'value': 72, 'unit': 'bpm'}
              ],
            }),
      ],
      child: MaterialApp(
          home: Scaffold(
              body: CircleHome(
        patientId: 'qa',
        name: 'Elena QA',
        elder: false,
        family: true,
        showCaregivers: true,
        unread: 2,
        onSelect: (_) {},
        onVitals: () {},
      ))),
    ));
    await t.pumpAndSettle();
    expect(find.text('Avisos sin leer: 2'), findsOneWidget);
    expect(
        find.text('SIMULACIÓN · Sin interpretación clínica'), findsOneWidget);
    expect(find.text('72 bpm'), findsOneWidget);
    expect(find.textContaining('Ejemplo QA'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final size in [
    const Size(360, 740),
    const Size(780, 360),
    const Size(744, 1133),
    const Size(1024, 768),
  ]) {
    testWidgets('inicio de adulto mayor a 200% en $size', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      int? selected;
      await t.pumpWidget(ProviderScope(
          overrides: [
            circleOverviewProvider('qa').overrideWith((_) async => {})
          ],
          child: MaterialApp(
              builder: (c, child) => MediaQuery(
                  data: MediaQuery.of(c)
                      .copyWith(textScaler: const TextScaler.linear(2)),
                  child: child!),
              home: Scaffold(
                  body: CircleHome(
                patientId: 'qa',
                name: 'Elena QA',
                elder: true,
                compact: size.width > size.height && size.height < 480,
                showCaregivers: false,
                onSelect: (v) => selected = v,
                onMood: (_) {},
              )))));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.byKey(const Key('elder-photos')), 120);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('elder-photos')));
      expect(selected, 5);
      expect(find.byType(NavigationBar), findsNothing);
      expect(t.takeException(), isNull);
      expect(find.byKey(const Key('elder-two-columns')), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
      'tablet organiza el inicio y el check-in solo prepara un borrador',
      (t) async {
    t.view.physicalSize = const Size(1024, 768);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    String? draft;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ElderHome(
          name: 'Elena',
          onSelect: (_) {},
          onDraft: (value) => draft = value,
          overview: const SizedBox.shrink(),
        ),
      ),
    ));
    expect(find.byKey(const Key('elder-two-columns')), findsOneWidget);
    expect(t.getTopLeft(find.byKey(const Key('home-chat'))).dx,
        greaterThan(t.getTopLeft(find.text('¡Hola, Elena!')).dx));

    await t.tap(find.text('Bien'));
    await t.pumpAndSettle();
    await t.tap(find.text('Moderado'));
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect(draft, isNull);

    await t.tap(find.text('Regular'));
    await t.pumpAndSettle();
    await t.tap(find.text('Moderado'));
    await t.tap(find.text('Intensa'));
    expect(draft, isNull);
    await t.tap(find.text('Preparar mensaje'));
    await t.pumpAndSettle();
    expect(draft, 'Hoy me siento regular. Dolor: moderado. Rigidez: intensa.');
    expect(t.takeException(), isNull);
  });
  // El fallo de "Cuidadoras" partido en dos líneas se vio en el perfil de
  // familia: esta comprobación cubre los tres perfiles acompañantes.
  for (final profile in [
    RoleType.family,
    RoleType.caregiver,
    RoleType.doctor
  ]) {
    for (final scale in _navigationScales) {
      testWidgets(
          '$profile: cada etiqueta de la barra cabe entera a escala $scale',
          (t) async {
        t.view.physicalSize = const Size(360, 740);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        await _showWorkspace(t, profile, scale);
        final labels = switch (profile) {
          RoleType.family => ['Hoy', 'Salud', 'Mensajes', 'Marketplace', 'Más'],
          RoleType.caregiver => [
              'Hoy',
              'Registrar',
              'Familia',
              'Marketplace',
              'Más'
            ],
          _ => ['Inicio', 'Círculo', 'Salud', 'Más'],
        };
        _expectVisibleNavigationLabels(t, labels);
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets('La preferencia 200 % mantiene etiquetas y escala del cuerpo',
      (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await _showWorkspace(t, RoleType.elder, 1.15, appScale: 2);

    _expectVisibleNavigationLabels(
        t, const ['Inicio', 'Familia', 'Fotos', 'Juegos', 'Noticias', 'Más']);
    final barContext = t.element(find.byType(NavigationBar));
    expect(MediaQuery.textScalerOf(barContext).scale(20),
        inInclusiveRange(20, 26));
    final bodyContext = t.element(find.byType(ElderHome));
    expect(MediaQuery.textScalerOf(bodyContext).scale(20), 40);
    expect(t.takeException(), isNull);
  });
}
