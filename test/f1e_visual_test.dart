import 'package:agecare_app/features/news/news_screen.dart';
import 'news_screen_test.dart' show FakeSpeaker;
import 'package:agecare_app/features/console/console_catalog.dart';
import 'package:agecare_app/features/console/console_content.dart';
import 'package:agecare_app/features/entertainment/entertainment.dart';
import 'package:agecare_app/features/entertainment/entertainment_progress.dart';
import 'vitals_test.dart' show VitalsFake;
import 'package:agecare_app/features/vitals/vitals_panel.dart';
import 'package:agecare_app/features/controls/presentation/health_panel.dart';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/providers/core_providers.dart';
import 'package:agecare_app/core/theme/app_colors.dart';
import 'package:agecare_app/core/theme/app_theme.dart';
import 'package:agecare_app/features/assistant/assistant_screen.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/auth/presentation/screens/login_screen.dart';
import 'package:agecare_app/features/chat/data/chat_media_repository.dart';
import 'package:agecare_app/features/chat/data/chat_repository.dart';
import 'package:agecare_app/features/chat/presentation/chat_panel.dart';
import 'package:agecare_app/features/chat/presentation/members_panel.dart';
import 'package:agecare_app/features/controls/data/clinical_file_cache.dart';
import 'package:agecare_app/features/controls/presentation/controls_panel.dart';
import 'package:agecare_app/features/controls/presentation/documents_screen.dart';
import 'package:agecare_app/features/settings/terms_gate.dart';
import 'package:agecare_app/features/settings/terms_screen.dart';
import 'package:agecare_app/features/photos/photos_panel.dart';
import 'photos_test.dart' show PhotosFake;
import 'package:agecare_app/features/marketplace/market_controller.dart';
import 'package:agecare_app/features/marketplace/market_screen.dart';
import 'package:agecare_app/features/notifications/notifications_screen.dart';
import 'package:agecare_app/features/patients/domain/patient_model.dart';
import 'package:agecare_app/features/patients/presentation/providers/patients_providers.dart';
import 'package:agecare_app/features/patients/presentation/screens/circle_overview.dart';
import 'package:agecare_app/features/patients/presentation/screens/patient_workspace_screen.dart';
import 'package:agecare_app/features/routine/data/routine_repository.dart';
import 'package:agecare_app/features/routine/presentation/routine_panel.dart';
import 'package:agecare_app/features/settings/accessibility_preferences.dart';
import 'package:agecare_app/features/shell/presentation/screens/dashboard_screen.dart';
import 'package:agecare_app/features/wearable/wearable_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_test.dart' show FakeChat;
import 'clinical_files_panel_test.dart' show WidgetFilesCache;
import 'controls_test.dart' show FakeControls;
import 'marketplace_test.dart' show FakeMarket;
import 'routine_test.dart' show FakeRoutine;
import 'wearable_card_test.dart' show FakeRepo;

const _captureEnabled = bool.fromEnvironment('CAPTURE_QA');
const _captureKey = Key('visual-qa');
const _patientId = 'circulo-ficticio';
const _phone = Size(360, 800);
const _shortPhone = Size(360, 640);
const _sizes = [_shortPhone, _phone, Size(411, 914), Size(800, 1280)];
const _roles = {
  RoleType.family: 'familia',
  RoleType.caregiver: 'cuidadora',
  RoleType.doctor: 'medico',
  RoleType.elder: 'adulto-mayor',
};
const _list = Key('chat-messages');
const _send = Key('chat-send');
const _draft = Key('chat-draft');

late Uint8List _testPhoto;

class _VisualGamesStorage implements EntertainmentStorage {
  @override
  Future<String?> read(String account) async => null;

  @override
  Future<void> write(String account, String data) async {}
}

class _VisualSession extends SessionController {
  _VisualSession(this.role);

  final RoleType role;

  @override
  Future<SessionUser?> build() async => SessionUser(
        id: 'cuenta-ficticia',
        fullName:
            role == RoleType.elder ? 'Elena de Prueba' : 'Andrea de Prueba',
        email: 'qa@example.invalid',
        profile: role,
        emailVerified: true,
      );
}

class _VisualChat extends FakeChat {
  _VisualChat(RoleType role, {required bool photo}) {
    final base = DateTime(2026, 11, 24, 10);
    page = ChatPage([
      ChatMessage(
        id: 'bienvenida',
        author: 'Camila',
        text: '¿Cómo estuvo el paseo de esta mañana?',
        role: RoleType.family,
        createdAt: base,
        isMine: false,
      ),
      ChatMessage(
        id: 'respuesta',
        author: 'Andrea',
        text: 'Muy bien. Nos sentamos un rato a descansar.',
        role: role,
        createdAt: base.add(const Duration(minutes: 2)),
        isMine: true,
      ),
      ChatMessage(
        id: 'agenda',
        author: 'Camila',
        text: 'Gracias. Dejé anotada la próxima visita en la agenda.',
        role: RoleType.family,
        createdAt: base.add(const Duration(minutes: 3)),
        isMine: false,
      ),
      if (photo)
        ChatMessage(
          id: 'foto',
          author: 'Andrea',
          text: 'Una foto de la salida.',
          role: role,
          createdAt: base.add(const Duration(minutes: 5)),
          isMine: true,
          attachmentKind: 'image',
          canViewAttachment: true,
        ),
    ], canSend: true);
  }

  @override
  Future<List<CircleMember>> members(
          String patientId, CancelToken cancel) async =>
      [
        CircleMember.fromJson({
          'full_name': 'Camila de Prueba',
          'role': 'family',
          'is_owner': true,
        }),
        CircleMember.fromJson({
          'full_name': 'Elena de Prueba',
          'role': 'elder',
        }),
      ];
}

class _VisualMedia implements ChatMediaRepository {
  @override
  Future<Uint8List> load(String patientId, String messageId, String mime,
          CancelToken cancel) async =>
      _testPhoto;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _VisualPreferences implements PreferenceStore {
  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String value) async {}
}

void _viewport(WidgetTester t, Size size) {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  t.view.padding = const FakeViewPadding(top: 24, bottom: 24);
  t.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
  addTearDown(t.view.reset);
}

Future<void> _show(
  WidgetTester t,
  RoleType role,
  double scale, {
  bool dark = false,
  bool hasCircle = true,
  bool photo = false,
  Widget? home,
  ApiClient? api,
  List<Override> overrides = const [],
}) async {
  final patient = PatientModel(
    id: _patientId,
    fullName: 'Elena de Prueba',
    role: role,
    birthDate: DateTime(1952, 4, 8),
    isOwner: role == RoleType.family,
  );
  final routine = FakeRoutine()
    ..day = RoutineDay(
      date: '2026-11-24',
      canEdit: role != RoleType.elder,
      hasMore: false,
      activities: [
        RoutineActivity.fromJson({
          'activity_id': 'qa-paseo',
          'title': 'Salir al parque',
          'notes': 'Paseo con compañía',
          'activity_date': '2026-11-24',
          'activity_time': '09:00',
          'status': 'done',
          'version': 1,
          'can_edit': role == RoleType.family,
          'can_change_status': role != RoleType.elder,
        }),
      ],
    );
  await t.pumpWidget(RepaintBoundary(
    key: _captureKey,
    child: ProviderScope(
      overrides: [
        if (api == null)
          apiClientProvider.overrideWith((_) => throw StateError('Red en QA'))
        else
          apiClientProvider.overrideWithValue(api),
        sessionProvider.overrideWith(() => _VisualSession(role)),
        patientDetailProvider(_patientId).overrideWith((_) async => patient),
        myPatientsProvider.overrideWith((_) async => [if (hasCircle) patient]),
        accessibilityProvider
            .overrideWith((_) => AccessibilityController(_VisualPreferences())),
        circleOverviewProvider(_patientId).overrideWith((_) async => {
              'date': '2026-11-24',
              'agenda_available': true,
              'activities': [
                {'activity_time': '09:00', 'title': 'Salir al parque'},
              ],
              'doses': [],
            }),
        circleVitalsPreviewProvider(_patientId)
            .overrideWith((_) async => {'items': []}),
        vitalsRepositoryProvider.overrideWithValue(VitalsFake()),
        noticesFeedProvider.overrideWith((_) async => {
              'unread': 1,
              'items': [
                {
                  'key': 'ficticio',
                  'title': 'Cuidadora Camila',
                  'body': 'El paseo estuvo tranquilo.',
                  'created_at': '2026-12-08T20:00:00Z',
                  'read': false,
                  'patient_context': {'full_name': 'Elena de Prueba'},
                },
                {
                  'key': 'ficticio-leido',
                  'title': 'Se actualizó una actividad',
                  'read': true,
                  'patient_context': {'full_name': 'Elena de Prueba'},
                },
              ],
            }),
        wearableRepositoryProvider.overrideWith((ref, id) => FakeRepo()),
        routineRepositoryProvider.overrideWithValue(routine),
        photoRepositoryProvider.overrideWithValue(PhotosFake()),
        controlsRepositoryProvider.overrideWithValue(
            FakeControls()..canEdit = role != RoleType.elder),
        chatRepositoryProvider
            .overrideWithValue(_VisualChat(role, photo: photo)),
        chatMediaRepositoryProvider.overrideWithValue(_VisualMedia()),
        marketRepositoryProvider.overrideWithValue(FakeMarket()
          ..result = {
            'items': [
              {
                'caregiver_id': 'cuidadora-ficticia',
                'display_name': 'Camila de Prueba',
                'commune': 'Santiago',
              },
            ],
          }),
        ...overrides,
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('es', 'CL'),
        supportedLocales: const [Locale('es', 'CL')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: dark ? AppTheme.dark() : AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: home ?? const PatientWorkspaceScreen(patientId: _patientId),
      ),
    ),
  ));
  await t.pumpAndSettle();
}

Future<void> _capture(WidgetTester t, String name) async {
  if (!_captureEnabled) return;
  final boundary =
      t.renderObject<RenderRepaintBoundary>(find.byKey(_captureKey));
  await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('No se generó el PNG');
      final folder = await Directory('build/qa/visual').create(recursive: true);
      await File('${folder.path}/$name.png')
          .writeAsBytes(bytes.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

Future<void> _tap(WidgetTester t, Finder finder) async {
  expect(finder.hitTestable(), findsOneWidget);
  await t.tap(finder);
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
}

Future<void> _open(WidgetTester t, String key) async {
  final entry = find.byKey(Key(key));
  if (entry.hitTestable().evaluate().isEmpty) {
    final scroll = find.byType(Scrollable).first;
    await t.scrollUntilVisible(entry, 200, scrollable: scroll);
    await Scrollable.ensureVisible(t.element(entry), alignment: .5);
    await t.pumpAndSettle();
  }
  await _tap(t, entry);
}

void _chatGeometry(WidgetTester t,
    {required bool keyboard, bool expandedComposer = false}) {
  final bar = find.byKey(const Key('workspace-bottom-navigation'));
  final messages = t.getRect(find.byKey(_list));
  final send = t.getRect(find.byKey(_send));
  final field = t.getRect(find.byKey(_draft));
  final appBar = t.getRect(find.byType(AppBar)).bottom;
  final bottom = keyboard
      ? t.view.physicalSize.height - t.view.viewInsets.bottom
      : t.getTopLeft(bar).dy;
  expect(
      messages.height,
      expandedComposer
          ? greaterThan(0)
          : greaterThanOrEqualTo((bottom - appBar) / 2),
      reason:
          'Mensajes $messages, campo $field, envío $send, área $appBar–$bottom');
  expect(messages.bottom, lessThanOrEqualTo(field.top));
  expect(send.bottom, lessThanOrEqualTo(bottom));
  expect(send.bottom, closeTo(field.bottom, 1));
  expect(find.byKey(_send).hitTestable(), findsOneWidget);
  expect(find.byType(FloatingActionButton), findsNothing);
}

Future<void> _agendaGeometry(WidgetTester t, {required bool canChange}) async {
  final region = find.byKey(const Key('agenda-content'));
  final card = find.byKey(const Key('activity-qa-paseo'));
  final nav = find.byKey(const Key('workspace-bottom-navigation'));
  expect(t.getRect(region).bottom, t.getRect(nav).top);
  await t.scrollUntilVisible(card, 160,
      scrollable:
          find.descendant(of: region, matching: find.byType(Scrollable)).first);
  await Scrollable.ensureVisible(t.element(card), alignment: 1);
  await t.pumpAndSettle();
  final rect = t.getRect(card);
  expect(rect.bottom, lessThanOrEqualTo(t.getRect(nav).top));
  expect(rect.top, greaterThanOrEqualTo(t.getRect(region).top));
  if (canChange) {
    expect(find.byKey(const Key('activity-status-qa-paseo')).hitTestable(),
        findsOneWidget);
  }
  expect(find.byType(FloatingActionButton), findsNothing);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader('NunitoSans')
          ..addFont(rootBundle.load('assets/fonts/NunitoSans.ttf')))
        .load();
    await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
        .load();
    if (Platform.isWindows) {
      final emoji = File(r'C:\Windows\Fonts\seguiemj.ttf');
      if (await emoji.exists()) {
        await ui.loadFontFromList(await emoji.readAsBytes(),
            fontFamily: 'Segoe UI Emoji');
      }
    }
    _testPhoto = (await rootBundle.load('assets/mobile/game-lake.jpg'))
        .buffer
        .asUint8List();
  });

  test('superficies opacas y contraste AA en los tonos de los tres acentos',
      () {
    double contrast(Color a, Color b) =>
        (max(a.computeLuminance(), b.computeLuminance()) + .05) /
        (min(a.computeLuminance(), b.computeLuminance()) + .05);
    for (final accent in AgeCareAccent.values) {
      for (final highContrast in [false, true]) {
        for (final theme in [
          AppTheme.light(accent: accent, highContrast: highContrast),
          AppTheme.dark(accent: accent, highContrast: highContrast),
        ]) {
          final scheme = theme.colorScheme;
          expect(scheme.surface.a, 1);
          for (final tone in SectionTone.values) {
            final tint = tone.resolve(scheme);
            final page = Color.alphaBlend(
                tint.withValues(alpha: .52), theme.scaffoldBackgroundColor);
            for (final background in [tint, page]) {
              for (final foreground in [
                scheme.onSurface,
                scheme.onSurfaceVariant
              ]) {
                expect(
                    contrast(foreground, background), greaterThanOrEqualTo(4.5),
                    reason:
                        '$tone en ${theme.brightness}, $accent, contraste $highContrast');
              }
            }
          }
        }
      }
    }
  });

  for (final role in _roles.keys) {
    testWidgets(
        'Inicio y Salud apaisados a 640×360 con texto al 200% ${role.name}',
        (t) async {
      _viewport(t, const Size(640, 360));
      await _show(t, role, 2);
      expect(t.takeException(), isNull);
      if (role == RoleType.caregiver) {
        await _open(t, 'circle-tab-register');
      } else if (role == RoleType.elder) {
        expect(find.text('Mis signos'), findsOneWidget);
        expect(find.byKey(const Key('circle-tab-health')), findsNothing);
        expect(find.byType(HealthPanel, skipOffstage: false), findsNothing);
      } else {
        await _open(t, 'circle-tab-health');
        await _open(t, 'health-controls');
        expect(find.byKey(const Key('controls-refresh')).hitTestable(),
            findsOneWidget);
      }
      expect(t.takeException(), isNull);
    });
  }

  for (final role in _roles.keys) {
    for (final size in _sizes) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('${_roles[role]} ${size.width} × ${size.height} al $scale',
            (t) async {
          _viewport(t, size);
          await _show(t, role, scale);
          expect(t.takeException(), isNull);
          final capture = size == _phone && scale == 1;
          final name = _roles[role];
          if (capture) await _capture(t, '${name}_inicio_claro');
          if (size == _phone && scale == 2) {
            await _capture(t, '${name}_inicio_360x800_200_claro');
          }

          if (role == RoleType.doctor) {
            expect(find.byKey(const Key('circle-tab-chat')), findsNothing);
            expect(find.text('Últimos signos vitales'), findsOneWidget);
          } else {
            await _open(t, 'circle-tab-chat');
            _chatGeometry(t, keyboard: false);
            if (capture) await _capture(t, '${name}_chat_claro');
          }

          await _open(t, 'circle-tab-record');
          if (role == RoleType.caregiver) {
            await _open(t, 'circle-tab-register');
            if (capture) await _capture(t, 'cuidadora_registrar_claro');
            final controls = find.text('Controles de salud');
            await t.scrollUntilVisible(controls, 140);
            final controlTile =
                find.ancestor(of: controls, matching: find.byType(ListTile));
            await Scrollable.ensureVisible(t.element(controlTile),
                alignment: .4);
            await t.pumpAndSettle();
            await _tap(t, controlTile);
          } else if (role == RoleType.elder) {
            expect(find.text('Mis signos'), findsOneWidget);
            expect(find.byKey(const Key('circle-tab-health')), findsNothing);
            expect(find.byType(HealthPanel, skipOffstage: false), findsNothing);
          } else {
            await _open(t, 'circle-tab-health');
            if (role == RoleType.doctor) {
              expect(find.byType(VitalsPanel), findsOneWidget);
              expect(find.byKey(const Key('vitals-simulate')), findsNothing);
              await _open(t, 'health-controls');
            }
          }
          expect(find.byKey(const Key('controls-list')),
              role == RoleType.elder ? findsNothing : findsOneWidget);
          expect(t.takeException(), isNull);
          if (capture && role == RoleType.family) {
            await _capture(t, 'familia_salud_claro');
          }

          if (role == RoleType.doctor) {
            // D1 removes the inaccessible agenda; health photos are clinical.
            expect(find.byKey(const Key('circle-tab-agenda')), findsNothing);
            await _open(t, 'health-photos');
            expect(find.text('Fotografías clínicas'), findsWidgets);
          } else {
            await _open(t, 'circle-tab-record');
            await _open(t, 'circle-tab-agenda');
            if (capture && role == RoleType.family) {
              await _capture(t, 'familia_agenda_claro');
            }
            await _agendaGeometry(t, canChange: role != RoleType.elder);
            if (capture && role == RoleType.family) {
              await _capture(t, 'familia_agenda_ultima_tarjeta_claro');
            }
            if (size == _shortPhone && scale == 2 && role == RoleType.family) {
              await _capture(t, 'familia_agenda_360x640_200_claro');
            }
          }

          await _open(t, 'circle-tab-more');
          if (capture && role == RoleType.family) {
            await _capture(t, 'familia_mas_claro');
          }
          await _tap(t, find.text('Mi círculo'));
          final members = find.text('Integrantes del círculo');
          await t.scrollUntilVisible(members, 150,
              scrollable: find.descendant(
                  of: find.byType(MembersPanel),
                  matching: find.byType(Scrollable)));
          await Scrollable.ensureVisible(t.element(members), alignment: .4);
          await t.pumpAndSettle();
          expect(members.hitTestable(), findsOneWidget);
          if (capture && role == RoleType.family) {
            await _capture(t, 'familia_integrantes_claro');
          }
          expect(t.takeException(), isNull);
        });
      }
    }

    testWidgets(
        '${_roles[role]} oscuro: ${role == RoleType.doctor ? 'signos y controles sin chat' : 'chat y controles'}',
        (t) async {
      _viewport(t, _phone);
      await _show(t, role, 1, dark: true, photo: role == RoleType.family);
      final name = _roles[role];
      await _capture(t, '${name}_inicio_oscuro');
      if (role == RoleType.doctor) {
        expect(find.byKey(const Key('circle-tab-chat')), findsNothing);
        expect(find.byType(ChatPanel), findsNothing);
        await _open(t, 'circle-tab-health');
        expect(find.byType(VitalsPanel), findsOneWidget);
        await _capture(t, 'medico_signos_oscuro');
        await _open(t, 'health-controls');
        expect(find.byKey(const Key('controls-list')), findsOneWidget);
        await _capture(t, 'medico_controles_oscuro');
        expect(t.takeException(), isNull);
        return;
      }
      await _open(t, 'circle-tab-chat');
      _chatGeometry(t, keyboard: false);
      if (role == RoleType.caregiver) {
        expect(find.byKey(const Key('chat-photo')), findsNothing);
        expect(find.byKey(const Key('chat-voice')), findsOneWidget);
        expect(find.byKey(_send).hitTestable(), findsOneWidget);
      }
      if (role == RoleType.family) {
        final image = find.bySemanticsLabel('Foto adjunta del círculo');
        expect(image, findsOneWidget);
        expect(t.getSize(image).height, lessThanOrEqualTo(220));
        await t.runAsync(
            () => precacheImage(MemoryImage(_testPhoto), t.element(image)));
        await t.pumpAndSettle();
        await _capture(t, 'familia_chat_foto_oscuro');
        await _tap(t, image);
        expect(find.text('Foto del círculo'), findsOneWidget);
        await _tap(t, find.text('Cerrar'));
      } else {
        await _capture(t, '${name}_chat_oscuro');
      }
      await _open(t, 'circle-tab-record');
      if (role == RoleType.caregiver) {
        await _open(t, 'circle-tab-register');
        await _capture(t, 'cuidadora_registrar_oscuro');
        await _tap(t, find.text('Controles de salud'));
      } else if (role == RoleType.elder) {
        expect(find.text('Mis signos'), findsOneWidget);
        expect(find.byKey(const Key('circle-tab-health')), findsNothing);
        expect(find.byType(HealthPanel, skipOffstage: false), findsNothing);
      } else {
        await _open(t, 'circle-tab-health');
      }
      if (role == RoleType.family) {
        await _capture(t, 'familia_salud_oscuro');
        await _open(t, 'circle-tab-record');
        await _open(t, 'circle-tab-agenda');
        await _agendaGeometry(t, canChange: true);
        await _capture(t, 'familia_agenda_ultima_tarjeta_oscuro');
        await _open(t, 'circle-tab-more');
        await _capture(t, 'familia_mas_oscuro');
        await _tap(t, find.text('Mi círculo'));
        await _capture(t, 'familia_integrantes_oscuro');
      }
      expect(t.takeException(), isNull);
    });
  }

  for (final role in [RoleType.family, RoleType.elder]) {
    testWidgets('${_roles[role]} envía a 360 × 640 al 200 % con teclado',
        (t) async {
      _viewport(t, _shortPhone);
      await _show(t, role, 2);
      await _open(t, 'circle-tab-chat');
      final field = find.byKey(_draft);
      await t.tap(field);
      t.view.viewInsets = const FakeViewPadding(bottom: 300);
      t.view.padding = const FakeViewPadding(top: 24);
      await t.pumpAndSettle();
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.textContaining('/2000'), findsNothing);
      _chatGeometry(t, keyboard: true);
      final emptyHeight = t.getSize(field).height;
      const message = 'Hola,\nbien.';
      await t.enterText(field, message);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(field).maxLines, 2);
      expect(t.getSize(field).height, greaterThan(emptyHeight));
      _chatGeometry(t, keyboard: true, expandedComposer: true);
      await _capture(t, '${_roles[role]}_chat_360x640_200_teclado_simulado');
      for (final key in [
        _send,
        const Key('chat-photo'),
        const Key('chat-voice')
      ]) {
        final size = t.getSize(find.byKey(key));
        final target = role == RoleType.elder ? 56 : 48;
        expect(size.width, greaterThanOrEqualTo(target));
        expect(size.height, greaterThanOrEqualTo(target));
      }
      await _tap(t, find.byKey(_send));
      final scope =
          ProviderScope.containerOf(t.element(find.byType(ChatPanel)));
      final chat = scope.read(chatRepositoryProvider) as FakeChat;
      expect(chat.sends.single.$1, message);
      expect(t.widget<TextField>(find.byKey(_draft)).controller!.text, isEmpty);
    });
  }

  testWidgets('el campo crece y solo el botón envía el borrador multilínea',
      (t) async {
    _viewport(t, _phone);
    await _show(t, RoleType.family, 1,
        home: const PatientWorkspaceScreen(
            patientId: _patientId, initialSection: 'chat'));
    final field = find.byKey(_draft);
    final input = t.widget<TextField>(field);
    final emptyHeight = t.getSize(field).height;
    expect(input.minLines, 1);
    expect(input.maxLines, 4);
    expect(input.keyboardType, TextInputType.multiline);
    expect(input.textInputAction, TextInputAction.newline);
    _chatGeometry(t, keyboard: false);

    const firstLine =
        'Este mensaje es lo bastante largo para continuar en varias líneas del chat.';
    await t.enterText(field, firstLine);
    await t.pumpAndSettle();
    expect(t.getSize(field).height, greaterThan(emptyHeight));
    _chatGeometry(t, keyboard: false, expandedComposer: true);

    final scope = ProviderScope.containerOf(t.element(find.byType(ChatPanel)));
    final chat = scope.read(chatRepositoryProvider) as FakeChat;
    await t.testTextInput.receiveAction(TextInputAction.newline);
    expect(chat.sends, isEmpty);
    final message = '$firstLine\nSeguimos hablando.';
    // El IME entrega el salto de línea como parte del valor editado.
    t.testTextInput.updateEditingValue(TextEditingValue(
      text: message,
      selection: TextSelection.collapsed(offset: message.length),
    ));
    await t.pumpAndSettle();
    expect(input.controller!.text, message);
    await t.testTextInput.receiveAction(TextInputAction.send);
    await t.pumpAndSettle();
    expect(chat.sends, isEmpty);
    expect(input.controller!.text, message);

    await _tap(t, find.byKey(_send));
    expect(chat.sends.single.$1, message);
  });

  testWidgets('contador de chat solo aparece cerca del límite', (t) async {
    _viewport(t, _phone);
    await _show(t, RoleType.family, 1,
        home: const PatientWorkspaceScreen(
            patientId: _patientId, initialSection: 'chat'));
    await t.enterText(find.byKey(_draft), 'a' * 1799);
    await t.pumpAndSettle();
    expect(find.textContaining('/2000'), findsNothing);
    await t.enterText(find.byKey(_draft), 'a' * 1800);
    await t.pumpAndSettle();
    expect(find.text('1800/2000'), findsOneWidget);
    expect(find.byKey(_send).hitTestable(), findsOneWidget);
  });

  testWidgets('captura la puerta de términos con una aceptación pendiente',
      (t) async {
    _viewport(t, _phone);
    await _show(t, RoleType.family, 1,
        home: const TermsScreen(requiredGate: true),
        overrides: [
          termsDecisionProvider.overrideWith((_, __) async => (
                pending: true,
                data: {
                  'configured': true,
                  'version': 'qa-1',
                  'requires_acceptance': true,
                  'documents': [
                    {
                      'document': 'terms',
                      'version': 'QA',
                      'content':
                          'AgeCare ayuda a la familia a coordinar cuidados.'
                    },
                    {
                      'document': 'privacy',
                      'version': 'QA',
                      'content':
                          'Tu rol determina qué puedes ver en el círculo.'
                    },
                  ],
                },
              )),
        ]);
    expect(
        find
            .text(
                'Para continuar, acepta los términos de uso y la política de privacidad.')
            .hitTestable(),
        findsOneWidget);
    expect(find.text('Aceptar y continuar').hitTestable(), findsOneWidget);
    expect(find.text('Cerrar sesión').hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
    await _capture(t, 'puerta_terminos_claro');
  }, skip: !_captureEnabled);

  testWidgets('captura Documentos vacío y con un PDF elegido', (t) async {
    _viewport(t, _phone);
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        if (request.method != 'GET' ||
            request.path != '/patients/$_patientId/controls') {
          throw StateError('Solicitud inesperada en QA: ${request.path}');
        }
        handler
            .resolve(Response(requestOptions: request, statusCode: 200, data: {
          'can_edit': true,
          'items': [],
          'document_request_id_supported': true,
        }));
      }));
    final api = ApiClient(dioClient: dio);
    addTearDown(api.dispose);
    await _show(t, RoleType.family, 1, api: api, overrides: [
      clinicalFileCacheProvider.overrideWithValue(WidgetFilesCache()),
    ], home: Consumer(builder: (_, ref, __) {
      if (ref.watch(sessionProvider).valueOrNull == null) {
        return const SizedBox.shrink();
      }
      return const DocumentsScreen(patient: _patientId);
    }));
    expect(
        find.text('No hay documentos cargados.').hitTestable(), findsOneWidget);
    expect(
        find.byKey(const Key('documents-pick')).hitTestable(), findsOneWidget);
    expect(
        find.byKey(const Key('documents-photo')).hitTestable(), findsOneWidget);
    await _capture(t, 'documentos_vacio_claro');

    await _open(t, 'documents-pick');
    expect(find.textContaining('Seleccionado: qa.pdf').hitTestable(),
        findsOneWidget);
    expect(
        find.byKey(const Key('documents-title')).hitTestable(), findsOneWidget);
    expect(
        find.byKey(const Key('documents-send')).hitTestable(), findsOneWidget);
    await _capture(t, 'documentos_archivo_elegido_claro');
  }, skip: !_captureEnabled);

  testWidgets('captura Fotografías clínicas al elegir y previsualizar',
      (t) async {
    _viewport(t, _phone);
    await _show(t, RoleType.family, 1, overrides: [
      photoPickerProvider
          .overrideWithValue(({destination}) async => _testPhoto),
    ]);
    await _open(t, 'circle-tab-health');
    final documents = find.byKey(const Key('health-documents'));
    expect(t.widget<ActionChip>(documents).avatar, isA<Icon>());
    expect(t.getSize(documents).height, greaterThanOrEqualTo(48));
    await _open(t, 'health-photos');
    expect(find.text('Para PDF o Word, abre Documentos').hitTestable(),
        findsOneWidget);
    expect(find.byKey(const Key('photos-pick')).hitTestable(), findsOneWidget);
    await _capture(t, 'fotografias_clinicas_subir_claro');

    await _open(t, 'photos-pick');
    expect(find.text('Foto seleccionada').hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('photos-share')).hitTestable(), findsOneWidget);
    await t.runAsync(() => precacheImage(
        MemoryImage(_testPhoto), t.element(find.byType(PhotosPanel))));
    await t.pumpAndSettle();
    await _capture(t, 'fotografias_clinicas_vista_previa_claro');
  }, skip: !_captureEnabled);

  testWidgets('Marketplace separa cuidadoras y artículos publicados',
      (t) async {
    _viewport(t, _phone);
    await _show(t, RoleType.family, 1, home: const MarketScreen(), overrides: [
      consoleFeedProvider(consoleProductsQuery).overrideWith((_) async => [
            {
              'name': 'Artículo ficticio',
              'image_url': 'https://tienda.example/articulo.jpg',
              'category': 'Apoyo',
              'price_clp': 1000
            }
          ]),
    ]);
    expect(find.text('Marketplace'), findsOneWidget);
    expect(find.text('Cuidadoras').hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('listing-cuidadora-ficticia')), findsOneWidget);
    await _capture(t, 'marketplace_cuidadoras_claro');
    await _tap(t, find.text('Artículos'));
    expect(find.text('Artículo ficticio').hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('listing-cuidadora-ficticia')), findsNothing);
    await _capture(t, 'marketplace_articulos_claro');
    await _tap(t, find.text('Artículo ficticio'));
    expect(find.text('Me interesa'), findsOneWidget);
    await _capture(t, 'marketplace_articulo_detalle_claro');
    await _tap(t, find.byType(BackButton));
    await _tap(t, find.text('Cuidadoras'));
    expect(find.byKey(const Key('listing-cuidadora-ficticia')), findsOneWidget);
  });

  testWidgets(
      'Marketplace de Cuidadora conserva las consultas y oculta Artículos',
      (t) async {
    _viewport(t, const Size(320, 800));
    await _show(t, RoleType.caregiver, 2,
        home: const MarketScreen(),
        overrides: [
          consoleFeedProvider(consoleProductsQuery)
              .overrideWith((_) async => []),
        ]);
    expect(find.text('Mis consultas').hitTestable(), findsOneWidget);
    expect(find.text('Artículos'), findsNothing);
    expect(find.text('Cuidadoras'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('captura Planes y la cuadrícula ancha de Juegos', (t) async {
    _viewport(t, _phone);
    await _show(t, RoleType.family, 1, home: const PlansScreen());
    expect(find.text('Gratis').hitTestable(), findsOneWidget);
    expect(find.text('Pro').hitTestable(), findsOneWidget);
    await _capture(t, 'planes_gratis_pro_claro');

    await t.pumpWidget(const SizedBox.shrink());
    t.view.physicalSize = const Size(900, 700);
    await _show(t, RoleType.elder, 1.3,
        dark: true,
        home: const Scaffold(body: EntertainmentHub()),
        overrides: [
          entertainmentStorageProvider.overrideWithValue(_VisualGamesStorage()),
        ]);
    expect(find.text('Juegos'), findsOneWidget);
    expect(find.text('Chistes').hitTestable(), findsOneWidget);
    expect(find.text('Conecta los puntos').hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
    await _capture(t, 'juegos_dos_columnas_oscuro');
  }, skip: !_captureEnabled);

  for (final (size, label) in [
    (_phone, 'celular'),
    (const Size(1280, 800), 'tablet'),
    (const Size(1920, 1080), 'bluestacks'),
  ]) {
    testWidgets('captura Juegos y Chistes en oscuro: $label', (t) async {
      _viewport(t, size);
      await _show(t, RoleType.elder, 1.3,
          dark: true,
          home: const Scaffold(body: EntertainmentHub()),
          overrides: [
            entertainmentStorageProvider
                .overrideWithValue(_VisualGamesStorage()),
          ]);
      await _capture(t, 'juegos_${label}_oscuro');
      await _tap(t, find.text('Chistes'));
      await t.scrollUntilVisible(find.text('Cuéntame un chiste 🎤'), 180,
          scrollable: find.byType(Scrollable).first);
      await t.pumpAndSettle();
      expect(find.text('Cuéntame un chiste 🎤').hitTestable(), findsOneWidget);
      await _capture(t, 'chistes_${label}_oscuro');
    }, skip: !_captureEnabled);
  }

  for (final (title, file) in [
    ('Conecta los puntos', 'puntos'),
    ('Rompecabezas', 'rompecabezas'),
    ('Encuentra las diferencias', 'diferencias'),
    ('Memoria de parejas', 'memoria'),
    ('Adivinanzas', 'adivinanzas'),
    ('Sopa de letras sencilla', 'sopa'),
  ]) {
    testWidgets('captura en oscuro cada juego: $file', (t) async {
      _viewport(t, _phone);
      await _show(t, RoleType.elder, 1.3,
          dark: true,
          home: const Scaffold(body: EntertainmentHub()),
          overrides: [
            entertainmentStorageProvider
                .overrideWithValue(_VisualGamesStorage()),
          ]);
      final card = find.byKey(ValueKey('activity-card-$title'));
      await t.scrollUntilVisible(card, 200,
          scrollable: find.byType(Scrollable).first);
      await Scrollable.ensureVisible(t.element(card), alignment: .5);
      await t.pumpAndSettle();
      await _tap(t, card);
      await _capture(t, 'juego_${file}_oscuro');
      if (file == 'sopa') {
        await t.drag(find.byType(Scrollable).first, const Offset(0, -520));
        await t.pumpAndSettle();
        await _capture(t, 'juego_sopa_tablero_oscuro');
      }
    }, skip: !_captureEnabled);
  }

  testWidgets('captura las fotos del catálogo propio', (t) async {
    _viewport(t, _phone);
    await _show(t, RoleType.family, 1,
        home: const ProductsScreen(),
        overrides: [
          consoleFeedProvider(consoleProductsQuery)
              .overrideWith((_) async => []),
        ]);
    await t.runAsync(() async {
      for (final element in find.byType(Image).evaluate().toList()) {
        await precacheImage((element.widget as Image).image, element);
      }
    });
    await t.pumpAndSettle();
    await _capture(t, 'catalogo_propio_claro');
    await _tap(t, find.text('Andador plegable con asiento'));
    await t.runAsync(() async {
      for (final element in find.byType(Image).evaluate().toList()) {
        await precacheImage((element.widget as Image).image, element);
      }
    });
    await t.pumpAndSettle();
    await _capture(t, 'catalogo_propio_detalle_claro');
  }, skip: !_captureEnabled);

  testWidgets('captura Noticias tablet sin cortar la noticia destacada',
      (t) async {
    _viewport(t, const Size(1920, 1080));
    await _show(t, RoleType.elder, 1.3,
        dark: true,
        home: const Scaffold(body: NewsScreen()),
        overrides: [
          newsSpeakerProvider.overrideWithValue(FakeSpeaker()),
          newsImageSourceProvider
              .overrideWithValue((_, __) => MemoryImage(_testPhoto)),
          newsFeedProvider.overrideWith((_) async => [
                NewsItem(
                  id: 'noticia-qa',
                  title: 'Un observatorio abre sus puertas',
                  summary: 'Una jornada para conocer el cielo local.',
                  sourceName: 'Fuente ficticia',
                  sourceUrl: Uri.parse('https://noticias.example/ciencia'),
                  publishedAt: DateTime(2026, 12, 8),
                  category: 'ciencia',
                  imageUrl: Uri.parse('https://noticias.example/ciencia.jpg'),
                  imageCredit: 'Imagen: Archivo QA',
                ),
              ]),
        ]);
    expect(find.text('Un observatorio abre sus puertas').hitTestable(),
        findsWidgets);
    expect(find.text('Escuchar todas 🔊').hitTestable(), findsOneWidget);
    expect(find.text('Imagen: Imagen: Archivo QA'), findsNothing);
    await _capture(t, 'noticias_tablet_oscuro');
  }, skip: !_captureEnabled);

  for (final (size, scale, dark) in [
    for (final size in _sizes)
      for (final scale in [1.0, 1.3, 2.0]) (size, scale, false),
    (_phone, 1.0, true),
    (_shortPhone, 2.0, true),
  ]) {
    final mode = dark ? 'oscuro' : 'claro';
    testWidgets('pantallas independientes $size al $scale en $mode', (t) async {
      _viewport(t, size);
      for (final (name, screen, hasCircle, end) in [
        (
          'inicio_sesion',
          const LoginScreen(),
          true,
          find.byKey(const Key('login-submit'))
        ),
        (
          'mis_circulos',
          const DashboardScreen(showCircleList: true),
          true,
          find.byKey(const Key('patient-$_patientId'))
        ),
        (
          'inicio_sin_circulo',
          const DashboardScreen(),
          false,
          find.byKey(const Key('create-patient'))
        ),
        (
          'cuidadoras',
          const MarketScreen(),
          true,
          find.byKey(const Key('listing-cuidadora-ficticia'))
        ),
        (
          'avisos',
          const NotificationsScreen(),
          true,
          find.byKey(const Key('notice-ficticio'))
        ),
        (
          'asistente',
          const AssistantScreen(patientId: _patientId),
          true,
          find.byKey(const Key('assistant-send'))
        ),
      ]) {
        await _show(t, RoleType.family, scale,
            home: screen, dark: dark, hasCircle: hasCircle);
        if (screen is LoginScreen) {
          await t.runAsync(() => precacheImage(
              const AssetImage('assets/mobile/agecare-logo-transparente.png'),
              t.element(find.byType(LoginScreen))));
          await t.pumpAndSettle();
        }
        if (end.hitTestable().evaluate().isEmpty) {
          await t.scrollUntilVisible(end, 160,
              scrollable: find.byType(Scrollable).first);
          await Scrollable.ensureVisible(t.element(end), alignment: .6);
          await t.pumpAndSettle();
        }
        expect(end.hitTestable(), findsOneWidget);
        if (size == _phone && scale == 1) {
          await _capture(t, '${name}_$mode');
        }
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      }
    });
  }
}
