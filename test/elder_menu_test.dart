import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/theme/app_theme.dart';
import 'package:agecare_app/core/utils/care_urgency.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/news/news_screen.dart';
import 'package:agecare_app/features/notifications/notifications_screen.dart';
import 'package:agecare_app/features/wearable/spike_connector.dart';
import 'package:agecare_app/features/patients/domain/patient_model.dart';
import 'package:agecare_app/features/patients/presentation/providers/patients_providers.dart';
import 'package:agecare_app/features/patients/presentation/screens/patient_workspace_screen.dart';
import 'package:agecare_app/features/patients/presentation/screens/circle_overview.dart';
import 'package:agecare_app/features/patients/presentation/screens/elder_home.dart';
import 'package:agecare_app/features/wearable/wearable_repository.dart';
import 'wearable_card_test.dart' show FakeRepo, FakeConnector;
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
    const Size(320, 640),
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

  for (final doctor in [false, true]) {
    testWidgets('Vista previa usa el total diario de pasos (médico: $doctor)',
        (t) async {
      final today = santiagoCivilTime(DateTime.now());
      final day = DateTime.utc(today.year, today.month, today.day)
          .toIso8601String()
          .split('T')
          .first;
      final last = DateTime.utc(today.year, today.month, today.day, 12, 30)
          .subtract(today.timeZoneOffset);
      await t.pumpWidget(ProviderScope(
        overrides: [
          circleVitalsPreviewProvider('qa').overrideWith((_) async => {
                'items': [
                  {
                    'type': 'steps',
                    'value': 1200,
                    'unit': 'pasos',
                    'source': 'manual',
                    'measured_at': last
                        .subtract(const Duration(days: 1))
                        .toIso8601String(),
                  },
                ],
                'summary': {
                  'steps': {
                    'days': [
                      {
                        'date': day,
                        'total': 3600,
                        'source': 'wearable',
                        'complete': true
                      },
                    ],
                    'today_samples': [
                      for (final at in [
                        last.subtract(const Duration(minutes: 15)),
                        last
                      ])
                        {'value': 1200, 'measured_at': at.toIso8601String()},
                    ],
                  },
                },
              }),
        ],
        child: MaterialApp(
            home: Scaffold(
                body: CircleVitalsPreview(
                    patientId: 'qa', doctor: doctor, onTap: () {}))),
      ));
      await t.pumpAndSettle();
      expect(find.text('3600 pasos hoy', findRichText: true), findsOneWidget);
      expect(find.textContaining('1200', findRichText: true), findsNothing);
      expect(find.textContaining('Origen: reloj'), findsOneWidget);
      expect(find.text('Medido hoy 12:30'), findsOneWidget);
      expect(find.text('Aún no hay lecturas del reloj.'), findsNothing);
    });
  }

  testWidgets('La vista previa distingue un total del día anterior', (t) async {
    final civil = santiagoCivilTime(DateTime.now());
    final yesterday = DateTime.utc(civil.year, civil.month, civil.day - 1)
        .toIso8601String()
        .split('T')
        .first;
    await t.pumpWidget(ProviderScope(
      overrides: [
        circleVitalsPreviewProvider('qa').overrideWith((_) async => {
              'items': [
                {
                  'type': 'steps',
                  'value': 1200,
                  'unit': 'pasos',
                  'source': 'wearable'
                },
              ],
              'summary': {
                'steps': {
                  'days': [
                    {
                      'date': yesterday,
                      'total': 3600,
                      'source': 'wearable',
                      'complete': true
                    },
                  ]
                },
              },
            }),
      ],
      child: MaterialApp(
          home: Scaffold(
              body: CircleVitalsPreview(
        patientId: 'qa',
        doctor: true,
        onTap: () {},
      ))),
    ));
    await t.pumpAndSettle();
    expect(find.textContaining('3600', findRichText: true), findsNothing);
    expect(find.textContaining('1200', findRichText: true), findsNothing);
    expect(find.textContaining('no hay datos'), findsOneWidget);
    expect(find.text('Aún no hay lecturas del reloj.'), findsNothing);
  });

  for (final complete in [true, false, null]) {
    testWidgets('Vista previa sin total de pasos (datos completos: $complete)',
        (t) async {
      final today = santiagoCivilTime(DateTime.now());
      final day = DateTime.utc(today.year, today.month, today.day)
          .toIso8601String()
          .split('T')
          .first;
      await t.pumpWidget(ProviderScope(
        overrides: [
          circleVitalsPreviewProvider('qa').overrideWith((_) async => {
                'items': [
                  {
                    'type': 'steps',
                    'value': 1200,
                    'unit': 'pasos',
                    'source': 'manual'
                  },
                ],
                if (complete != null)
                  'summary': {
                    'steps': {
                      'days': [
                        {'date': day, 'total': null, 'complete': complete},
                      ],
                    },
                  },
              }),
        ],
        child: MaterialApp(
            home: Scaffold(
                body: CircleVitalsPreview(patientId: 'qa', onTap: () {}))),
      ));
      await t.pumpAndSettle();
      if (complete == null) {
        expect(find.text('1200 pasos', findRichText: true), findsOneWidget);
        expect(find.textContaining('Origen: entrada manual'), findsOneWidget);
      } else {
        expect(find.textContaining('1200', findRichText: true), findsNothing);
        expect(find.textContaining('Origen: entrada manual'), findsNothing);
        expect(
            find.text(
                complete ? 'Todavía no hay datos' : 'Total no disponible'),
            findsOneWidget);
      }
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
                {
                  'type': 'heart_rate',
                  'value': 72.0,
                  'unit': 'bpm',
                  'source': 'simulator',
                  'measured_at': '2026-12-10T14:00:00Z',
                  'out_of_range': true
                }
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
    expect(find.text('Últimos signos vitales'), findsOneWidget);
    expect(find.text('72 lpm'), findsOneWidget);
    expect(find.text('Fuera de rango'), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(find.text('Actualizar signos'), findsOneWidget);
    expect(find.textContaining('Ejemplo QA'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'Inicio mayor usa los signos de respaldo y actualiza al volver y sincronizar',
      (t) async {
    var loads = 0;
    final fake = FakeRepo()
      ..value = const WearableStatus(LinkState.active, true);
    await t.pumpWidget(ProviderScope(
      overrides: [
        circleOverviewProvider('qa').overrideWith((_) async => {}),
        circleVitalsPreviewProvider('qa').overrideWith((_) async {
          loads++;
          return {
            'items': [
              {
                'type': 'heart_rate',
                'value': 70.0 + loads,
                'unit': 'bpm',
                'source': 'simulator',
                'measured_at': '2026-12-10T14:00:00Z',
                'out_of_range': true
              },
            ]
          };
        }),
        wearableRepositoryProvider('qa').overrideWithValue(fake),
        spikeConnectorProvider.overrideWithValue(FakeConnector()),
      ],
      child: MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
              body: CircleHome(
            patientId: 'qa',
            name: 'Elena',
            elder: true,
            showCaregivers: false,
            onSelect: (_) {},
            manageWearable: true,
            onMood: (_) {},
          ))),
    ));
    await t.pumpAndSettle();
    expect(find.text('Mis signos'), findsOneWidget);
    expect(find.text('71'), findsOneWidget);
    expect(find.text('Fuera de rango'), findsOneWidget);
    expect(find.textContaining('SIMULACIÓN'), findsOneWidget);
    expect(t.getTopLeft(find.text('Mis signos')).dy,
        greaterThan(t.getTopLeft(find.text('¡Hola, Elena!')).dy));
    final watch = find.byKey(const Key('elder-smart-watch'));
    expect(watch, findsOneWidget);
    expect(find.text('Reloj inteligente'), findsOneWidget);
    expect(find.text('Sincronizar lecturas'), findsNothing);
    expect(fake.statusChecks, 1);
    expect(t.getTopLeft(watch).dy,
        greaterThan(t.getTopLeft(find.text('Mis signos')).dy));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('72'), findsOneWidget);
    await t.ensureVisible(watch);
    await t.tap(watch.hitTestable());
    await t.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Reloj inteligente'), findsOneWidget);
    expect(fake.statusChecks, 1);
    await t.ensureVisible(find.text('Sincronizar lecturas'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sincronizar lecturas').hitTestable());
    await t.pumpAndSettle();
    expect(fake.calls, contains('sync'));
    expect(fake.calls.where((call) => call == 'sync'), hasLength(1));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Reloj inteligente'), findsNothing);
    expect(find.text('73'), findsOneWidget);
    expect(loads, 3);
  });

  testWidgets('Mis signos permite reintentar y usa dos columnas si hay espacio',
      (t) async {
    await t.binding.setSurfaceSize(const Size(411, 860));
    addTearDown(() => t.binding.setSurfaceSize(null));
    var fail = true;
    await t.pumpWidget(ProviderScope(
      overrides: [
        circleVitalsPreviewProvider('qa').overrideWith((_) async {
          if (fail) throw StateError('Sin red');
          return {
            'items': [
              {'type': 'heart_rate', 'value': 70, 'unit': 'lpm'},
              {'type': 'steps', 'value': 475, 'unit': 'pasos'},
            ]
          };
        }),
      ],
      child: MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
              body: ElderHome(
            patientId: 'qa',
            name: 'Elena',
            overview: const SizedBox.shrink(),
            onSelect: (_) {},
          ))),
    ));
    await t.pumpAndSettle();
    expect(find.text('No pudimos cargar tus signos.'), findsOneWidget);
    fail = false;
    await t.tap(find.text('Reintentar').hitTestable());
    await t.pumpAndSettle();
    final pulse = find.byKey(const Key('vital-dashboard-heart_rate'));
    final oxygen = find.byKey(const Key('vital-dashboard-spo2'));
    final sleep = find.byKey(const Key('vital-dashboard-sleep'));
    final steps = find.byKey(const Key('vital-dashboard-steps'));
    expect(t.getTopLeft(pulse).dy, t.getTopLeft(oxygen).dy);
    expect(t.getTopLeft(pulse).dx, lessThan(t.getTopLeft(oxygen).dx));
    expect(t.getTopLeft(sleep).dy, greaterThan(t.getTopLeft(pulse).dy));
    expect(t.getRect(pulse).bottom, t.getRect(oxygen).bottom);
    expect(t.getRect(sleep).top, t.getRect(steps).top);
    expect(t.getRect(sleep).bottom, t.getRect(steps).bottom);

    Finder inCard(Finder card, Finder text) =>
        find.descendant(of: card, matching: text);
    final oxygenEmpty = inCard(oxygen, find.text('Todavía no hay datos'));
    final sleepEmpty =
        inCard(sleep, find.text('Aún no hay registros de sueño'));
    final oxygenReference = inCard(oxygen, find.textContaining('Referencia:'));
    final sleepReference = inCard(sleep, find.textContaining('Referencia:'));
    expect(t.getRect(oxygenEmpty).left, t.getRect(oxygenReference).left);
    expect(t.getRect(sleepEmpty).left, t.getRect(sleepReference).left);
    expect(t.getRect(oxygenEmpty).top - t.getRect(oxygen).top,
        t.getRect(sleepEmpty).top - t.getRect(sleep).top);
    expect(
      t.getRect(oxygenEmpty).top,
      greaterThanOrEqualTo(
          t.getRect(inCard(oxygen, find.text('Oxígeno'))).bottom),
    );

    final paragraph = t.renderObject<RenderParagraph>(
        inCard(oxygenReference, find.byType(RichText)));
    final reference = paragraph.text.toPlainText();
    final range = paragraph.getBoxesForSelection(TextSelection(
        baseOffset: reference.indexOf('95'), extentOffset: reference.length));
    expect(range.map((box) => box.top).toSet(), hasLength(1));
    expect(find.text('No pudimos cargar tus signos.'), findsNothing);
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
