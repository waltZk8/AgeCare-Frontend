import 'package:agecare_app/features/settings/terms_gate.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:agecare_app/features/patients/data/patients_repository.dart';
import 'package:agecare_app/features/patients/domain/patient_model.dart';
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/core/providers/core_providers.dart';
import 'package:agecare_app/core/router/app_router.dart';
import 'package:agecare_app/core/storage/token_storage.dart';
import 'package:agecare_app/core/theme/app_theme.dart';
import 'package:agecare_app/features/auth/data/auth_repository.dart';
import 'package:agecare_app/features/auth/domain/auth_result_model.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/auth/presentation/screens/account_screen.dart';
import 'package:agecare_app/features/elder_pairing/pairing_camera.dart';
import 'package:agecare_app/features/elder_pairing/pairing_owner_screen.dart';
import 'package:agecare_app/features/elder_pairing/pairing_repository.dart';
import 'package:agecare_app/features/elder_pairing/pairing_sign_in.dart';
import 'package:agecare_app/features/patients/presentation/providers/patients_providers.dart';
import 'package:agecare_app/features/settings/accessibility_preferences.dart';
import 'package:agecare_app/features/settings/more_screen.dart';

const _short = '012345678901';
const _secret = '0123456789abcdefghijklmnopqrstuvwxyz_-ABCDE';
const _link = 'agecare://pair?c=$_secret';
final _now = DateTime.utc(2026, 1, 2, 12);
const _assisted = SessionUser(
  id: 'elder-id',
  fullName: 'Elena',
  email: 'elder-fixture@assisted.agecare.invalid',
  profile: RoleType.elder,
  emailVerified: false,
);

class _FakePairing implements PairingRepository {
  PairingCurrent status = const PairingCurrent(PairingStatus.none);
  Completer<PairingCurrent>? loading;
  bool linked = false;
  Object? issueError;
  Object? statusError;
  Object? redeemError;
  int polls = 0;
  int removals = 0;
  int cancelled = 0;
  final received = <String>[];
  final devicePolls = <String>[];
  final claims = <(String, String)>[];
  Completer<void>? claiming;
  Object? claimError;
  bool approved = false;
  static const deviceLink = 'agecare://elder-join?c=$_secret';
  static const token = 'test-private-token';
  @override
  Future<DeviceGrant> startDevice(CancelToken cancel) async => DeviceGrant(
      deviceLink, _short, token, _now.add(const Duration(minutes: 15)));
  @override
  Future<DevicePoll> pollDevice(String token, CancelToken cancel) async {
    devicePolls.add(token);
    return (
      status: approved ? DeviceStatus.claimed : DeviceStatus.pending,
      session: approved ? _session() : null
    );
  }

  @override
  Future<void> claimDevice(
      String patientId, String code, CancelToken cancel) async {
    claims.add((patientId, code));
    await claiming?.future;
    if (claimError != null) throw claimError!;
    linked = true;
  }

  final issued = PairingIssued(
      'pairing-id', _link, _short, _now.add(const Duration(minutes: 15)));

  @override
  Future<PairingCurrent> current(String patientId, CancelToken cancel) async {
    polls++;
    if (statusError != null) throw statusError!;
    return loading == null ? status : loading!.future;
  }

  @override
  Future<PairingIssued> create(String patientId, CancelToken cancel) async {
    if (issueError != null) throw issueError!;
    status = PairingCurrent(PairingStatus.pending, expiresAt: issued.expiresAt);
    return issued;
  }

  @override
  Future<bool> hasElder(String patientId, CancelToken cancel) async => linked;

  @override
  Future<void> cancel(String patientId, CancelToken cancel) async {
    cancelled++;
    status = const PairingCurrent(PairingStatus.none);
  }

  @override
  Future<void> removeElder(String patientId, CancelToken cancel) async {
    removals++;
    linked = false;
  }

  @override
  Future<AuthResultModel> redeem(String code, CancelToken cancel) async {
    received.add(code);
    if (redeemError != null) throw redeemError!;
    return _session();
  }

  AuthResultModel _session() {
    return AuthResultModel(
      userId: _assisted.id,
      email: _assisted.email,
      profile: _assisted.profile,
      accessToken: 'access-fixture',
      refreshToken: 'refresh-fixture',
    );
  }
}

class _FakeAuth extends AuthRepository {
  _FakeAuth(ApiClient api, {this.initial})
      : super(apiClient: api, tokenStorage: TokenStorage());
  final SessionUser? initial;

  @override
  Future<SessionUser?> restore() async => initial;

  @override
  Future<SessionUser> adoptAssistedSession(
          AuthResultModel result, CancelToken cancel) async =>
      _assisted;
}

class _StreamCamera extends StatefulWidget {
  const _StreamCamera(this.stream, this.onCode);
  final Stream<String> stream;
  final ValueChanged<String> onCode;

  @override
  State<_StreamCamera> createState() => _StreamCameraState();
}

class _StreamCameraState extends State<_StreamCamera> {
  late final StreamSubscription<String> _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = widget.stream.listen(widget.onCode);
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

class _NoDevicePreferences implements PreferenceStore {
  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String value) async {}
}

Future<ProviderContainer> _mount(
  WidgetTester tester,
  Widget screen,
  _FakePairing repo, {
  DateTime Function()? clock,
  PairingCameraBuilder? camera,
  SessionUser? user,
  Future<void> Function(String)? copy,
  double scale = 1,
  Size size = const Size(800, 1280),
  PatientsRepository? patients,
  bool withRouter = false,
  bool requiresTerms = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final api = ApiClient();
  addTearDown(api.dispose);
  final container = ProviderContainer(overrides: [
    termsDecisionProvider.overrideWith((_, __) async => (
          pending: requiresTerms,
          data: {
            'configured': true,
            'version': 'qr-qa',
            'requires_acceptance': requiresTerms
          }
        )),
    apiClientProvider.overrideWithValue(api),
    authRepositoryProvider.overrideWithValue(_FakeAuth(api, initial: user)),
    pairingRepositoryProvider.overrideWithValue(repo),
    pairingClockProvider.overrideWithValue(clock ?? () => _now),
    pairingCameraProvider
        .overrideWithValue(camera ?? (_, __) => const SizedBox.expand()),
    pairingClipboardProvider.overrideWithValue(copy ?? (_) async {}),
    if (patients != null)
      patientsRepositoryProvider.overrideWithValue(patients),
    myPatientsProvider.overrideWith((_) async => []),
    accessibilityProvider
        .overrideWith((_) => AccessibilityController(_NoDevicePreferences())),
  ]);
  addTearDown(container.dispose);
  Widget scaled(BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale), disableAnimations: true),
        child: child!,
      );
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: withRouter
        ? MaterialApp.router(
            theme: AppTheme.light(),
            builder: scaled,
            routerConfig: container.read(routerProvider),
          )
        : MaterialApp(theme: AppTheme.light(), builder: scaled, home: screen),
  ));
  await container.read(sessionProvider.future);
  await tester.pumpAndSettle();
  return container;
}

const _owner = PairingOwnerScreen(patientId: 'patient', patientName: 'Elena');
const _signIn = PairingSignInScreen();

Future<void> _tap(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.scrollUntilVisible(target, 130,
      scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

const _family = SessionUser(
    id: 'owner',
    fullName: 'Familia QA',
    email: 'owner@example.invalid',
    profile: RoleType.family,
    emailVerified: true);
const _addFamily = 'Agregar a mi familiar mayor (escanear su QR)';

class _FakePatients implements PatientsRepository {
  _FakePatients({this.hasCircles = true});
  final bool hasCircles;

  @override
  Future<void> archive(String patientId, int version) async {
    throw StateError('No se esperaba archivar desde la vinculación.');
  }

  final created = <PatientModel>[];
  int lists = 0;

  @override
  Future<List<PatientModel>> listMyPatients({int page = 1}) async {
    lists++;
    if (!hasCircles) return const [];
    return const [
      PatientModel(
          id: 'owned',
          fullName: 'Ana QA',
          birthDate: null,
          role: RoleType.family,
          isOwner: true),
      PatientModel(
          id: 'other',
          fullName: 'Otra ficha',
          birthDate: null,
          role: RoleType.family),
    ];
  }

  @override
  Future<PatientModel> createPatient(
      {required String fullName,
      DateTime? birthDate,
      SexType? sex,
      String? photoUrl,
      List<String> conditions = const [],
      String? notes}) async {
    final patient = PatientModel(
        id: 'created',
        fullName: fullName,
        birthDate: birthDate,
        sex: sex,
        conditions: conditions,
        notes: notes,
        role: RoleType.family,
        isOwner: true);
    created.add(patient);
    return patient;
  }

  @override
  Future<PatientModel> getPatient(String patientId) =>
      throw UnimplementedError();
}

void main() {
  for (final retry in [false, true]) {
    testWidgets(
        'dashboard registers and claims the same patient (retry: $retry)',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues(
          {'agecare_accessibility_v1': 'fixture'});
      final repo = _FakePairing();
      final patients = _FakePatients(hasCircles: false);
      final camera = StreamController<String>.broadcast();
      addTearDown(camera.close);
      await _mount(tester, _signIn, repo,
          user: _family,
          withRouter: true,
          patients: patients,
          camera: (_, emit) => _StreamCamera(camera.stream, emit));
      await _tap(tester, _addFamily);
      camera.add(_link);
      await tester.pumpAndSettle();
      expect(find.text('Este QR no corresponde a la tablet de tu familiar.'),
          findsOneWidget);
      expect(find.text('Registrar a tu familiar'), findsNothing);
      await _tap(tester, 'Volver a escanear');
      camera.add(_FakePairing.deviceLink);
      await tester.pumpAndSettle();
      expect(find.text('Registrar a tu familiar'), findsOneWidget);
      expect(patients.lists, greaterThanOrEqualTo(1));
      expect(await const FlutterSecureStorage().readAll(),
          {'agecare_accessibility_v1': 'fixture'});
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Nombre completo'), 'Elena QA');
      await _tap(tester, 'Toca para seleccionar');
      await _tap(tester, 'Aceptar');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Padecimientos'), 'Ejemplo');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Notas (opcional)'), 'Nota QA');
      repo.claiming = Completer<void>();
      if (retry) {
        repo.claimError =
            const ApiException(statusCode: 0, code: 'NETWORK', message: '');
      }
      await _tap(tester, 'Crear círculo y conectar');
      expect(find.text('Conectando a tu familiar...'), findsOneWidget);
      repo.claiming!.complete();
      await tester.pumpAndSettle();
      expect(patients.created.single.birthDate, isNotNull);
      expect(patients.created.single.conditions, ['Ejemplo']);
      expect(patients.created.single.notes, 'Nota QA');
      expect(repo.claims, [('created', _secret)]);
      if (retry) {
        expect(find.textContaining('Sin conexión'), findsOneWidget);
        repo.claimError = null;
        await _tap(tester, 'Reintentar con Elena QA');
      }
      expect(find.text('¡Listo! Elena QA ya está conectado'), findsOneWidget);
      expect(
          repo.claims, [('created', _secret), if (retry) ('created', _secret)]);
      expect(patients.created, hasLength(1));
    });
  }

  testWidgets(
      'existing owner circle, expiry and fresh scan use no patient creation',
      (tester) async {
    final repo = _FakePairing();
    final patients = _FakePatients();
    final camera = StreamController<String>.broadcast();
    addTearDown(camera.close);
    await _mount(tester, _signIn, repo,
        user: _family,
        withRouter: true,
        patients: patients,
        camera: (_, emit) => _StreamCamera(camera.stream, emit));
    await _tap(tester, _addFamily);
    camera.add(_FakePairing.deviceLink);
    await tester.pumpAndSettle();
    expect(find.text('Registrar a tu familiar'), findsNothing);
    expect(find.text('Ana QA'), findsOneWidget);
    await tester.pump(const Duration(minutes: 15));
    await tester.pumpAndSettle();
    expect(find.textContaining('Este QR venció'), findsOneWidget);
    expect(repo.claims, isEmpty);
    camera.add(_FakePairing.deviceLink);
    await tester.pumpAndSettle();
    expect(find.text('Crear círculo y conectar'), findsNothing);
    expect(find.text('Otra ficha'), findsNothing);
    await _tap(tester, 'Ana QA');
    expect(repo.claims, [('owned', _secret)]);
    expect(find.text('¡Listo! Ana QA ya está conectado'), findsOneWidget);
    expect(patients.created, isEmpty);
  });

  testWidgets(
      'dashboard explains denied camera permission without opening registration',
      (tester) async {
    final repo = _FakePairing();
    await _mount(tester, _signIn, repo,
        user: _family,
        withRouter: true,
        camera: (_, __) => const PairingCameraProblem(permissionDenied: true));
    await _tap(tester, _addFamily);
    expect(find.textContaining('La cámara está desactivada'), findsOneWidget);
    expect(find.text('Registrar a tu familiar'), findsNothing);
    expect(repo.claims, isEmpty);
  });

  testWidgets(
      'tablet displays a claim QR and enters shell only after a private poll',
      (tester) async {
    final repo = _FakePairing();
    final container = await _mount(tester, _signIn, repo, withRouter: true);
    await _tap(tester, 'Soy adulto mayor: entrar con código QR');
    expect(tester.widget<QrImageView>(find.byType(QrImageView)).semanticsLabel,
        contains('familia'));
    expect(find.text('0123 4567 8901'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    expect(container.read(sessionProvider).valueOrNull, isNull);
    repo.approved = true;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(repo.devicePolls, [_FakePairing.token, _FakePairing.token]);
    expect(container.read(sessionProvider).valueOrNull?.isAssisted, isTrue);
    expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        '/shell');
    expect(repo.received, isEmpty);
  });

  testWidgets(
      'tablet hides its QR in background and expires before another poll',
      (tester) async {
    var now = _now;
    final repo = _FakePairing();
    await _mount(tester, _signIn, repo, clock: () => now);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.byType(QrImageView), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 10));
    expect(repo.devicePolls, isEmpty);
    now = _now.add(const Duration(minutes: 16));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Generar un nuevo QR'), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
    expect(repo.devicePolls, isEmpty);
  });

  testWidgets('family scans a tablet once for the selected patient',
      (tester) async {
    final repo = _FakePairing();
    final scans = StreamController<String>.broadcast();
    addTearDown(scans.close);
    await _mount(tester, _owner, repo,
        camera: (_, detect) => _StreamCamera(scans.stream, detect));
    await _tap(tester, 'Escanear al adulto mayor');
    scans.add(_link);
    await tester.pumpAndSettle();
    expect(repo.claims, isEmpty);
    await _tap(tester, 'Volver a escanear');
    scans.add(_FakePairing.deviceLink);
    scans.add(_FakePairing.deviceLink);
    await tester.pumpAndSettle();
    expect(repo.claims, [('patient', _secret)]);
    expect(find.text('Vinculación confirmada para Elena.'), findsOneWidget);
  });

  testWidgets(
      'family can claim using the numeric code when camera is unavailable',
      (tester) async {
    final repo = _FakePairing();
    await _mount(tester, _owner, repo,
        camera: (_, __) => const PairingCameraProblem(permissionDenied: true));
    await _tap(tester, 'Escanear al adulto mayor');
    await _tap(tester, 'Escribir el código de la tablet');
    await tester.enterText(find.byType(TextField), _short);
    await _tap(tester, 'Vincular tablet');
    expect(repo.claims, [('patient', _short)]);
  });

  testWidgets('owner loads, issues, counts down, copies and expires',
      (tester) async {
    final repo = _FakePairing()..loading = Completer<PairingCurrent>();
    var clock = _now;
    String? clipboard;
    await _mount(tester, _owner, repo,
        clock: () => clock, copy: (text) async => clipboard = text);
    expect(find.text('Preparando la conexión…'), findsOneWidget);
    repo.loading!.complete(const PairingCurrent(PairingStatus.none));
    repo.loading = null;
    await tester.pumpAndSettle();
    await _tap(tester, 'Generar código');
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('0123'), findsOneWidget);
    expect(find.text('Vence en 15:00'), findsOneWidget);
    await _tap(tester, 'Copiar código');
    expect(clipboard, _short);
    clock = _now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Vence en 14:59'), findsOneWidget);
    clock = repo.issued.expiresAt;
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(QrImageView), findsNothing);
    expect(
        find.text('Este código venció. Puedes generar otro.'), findsOneWidget);
  });

  testWidgets('owner polls for redemption and stops after leaving',
      (tester) async {
    final repo = _FakePairing();
    await _mount(tester, _owner, repo);
    expect(repo.polls, 1);
    repo.status = PairingCurrent(PairingStatus.redeemed, redeemedAt: _now);
    repo.linked = true;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(repo.polls, 2);
    expect(find.text('¡Listo! Elena ya está conectado'), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 10));
    expect(repo.polls, 2);
  });

  testWidgets('owner confirms removal and may cancel an active code',
      (tester) async {
    final repo = _FakePairing()
      ..linked = true
      ..status = PairingCurrent(PairingStatus.redeemed, redeemedAt: _now);
    await _mount(tester, _owner, repo);
    expect(find.text('Ya está conectado'), findsOneWidget);
    expect(find.text('Conectar de nuevo (nuevo QR)'), findsOneWidget);
    await _tap(tester, 'Quitar al adulto mayor');
    expect(find.text('¿Quitar al adulto mayor?'), findsOneWidget);
    expect(repo.removals, 0);
    await tester.tap(find.text('Quitar acceso'));
    await tester.pumpAndSettle();
    expect(repo.removals, 1);
    expect(find.text('Se cerró el acceso del adulto mayor a este círculo.'),
        findsOneWidget);
    await _tap(tester, 'Generar código');
    await _tap(tester, 'Cancelar código');
    expect(repo.cancelled, 1);
    expect(find.byType(QrImageView), findsNothing);
  });

  testWidgets('owner shows emission rate limit and retry', (tester) async {
    final repo = _FakePairing()..issueError = _error(429, 'RATE_LIMITED');
    await _mount(tester, _owner, repo);
    await _tap(tester, 'Generar código');
    expect(find.textContaining('Ya generaste cinco códigos'), findsOneWidget);
    repo.issueError = null;
    await _tap(tester, 'Generar código');
    expect(find.byType(QrImageView), findsOneWidget);
  });

  for (final (failure, message) in [
    (_error(403, 'FORBIDDEN'), 'No tienes acceso'),
    (_error(404, 'NOT_FOUND'), 'No tienes acceso'),
    (_error(404, 'PAIRING_DISABLED'), 'no está disponible'),
    (ApiException.network(), 'Sin conexión'),
  ]) {
    testWidgets('owner handles ${failure.code} and offers retry',
        (tester) async {
      final repo = _FakePairing()..statusError = failure;
      await _mount(tester, _owner, repo);
      expect(find.textContaining(message), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);
      repo.statusError = null;
      await _tap(tester, 'Reintentar');
      await _tap(tester, 'Generar código');
      expect(find.byType(QrImageView), findsOneWidget);
    });
  }

  testWidgets(
      'an existing elder without QR evidence is not treated as assisted',
      (tester) async {
    final repo = _FakePairing()..linked = true;
    await _mount(tester, _owner, repo);
    expect(find.textContaining('Ya hay un adulto mayor'), findsOneWidget);
    expect(find.text('Quitar al adulto mayor'), findsNothing);
    expect(find.byType(QrImageView), findsNothing);
  });

  testWidgets('pedir aceptación también bloquea la entrada por QR',
      (tester) async {
    final repo = _FakePairing();
    final container = await _mount(tester, const SizedBox.shrink(), repo,
        withRouter: true, requiresTerms: true);
    await _tap(tester, 'Soy adulto mayor: entrar con código QR');
    await _tap(tester, 'Prefiero escribir el código');
    await tester.enterText(find.byKey(const Key('pairing-code-field')), _short);
    await _tap(tester, 'Entrar');
    expect(container.read(sessionProvider).valueOrNull?.isAssisted, isTrue);
    expect(
        container.read(routerProvider).routeInformationProvider.value.uri.path,
        '/accept-terms');
    expect(find.text('Aceptar y continuar'), findsOneWidget);
  });

  testWidgets(
      'public QR login returns an unverified assisted user to the shell',
      (tester) async {
    final repo = _FakePairing();
    final container =
        await _mount(tester, const SizedBox.shrink(), repo, withRouter: true);
    final router = container.read(routerProvider);
    expect(router.routeInformationProvider.value.uri.path, '/login');
    await _tap(tester, 'Soy adulto mayor: entrar con código QR');
    expect(find.byType(PairingSignInScreen), findsOneWidget);
    await _tap(tester, 'Prefiero escribir el código');
    await tester.enterText(find.byKey(const Key('pairing-code-field')), _short);
    await _tap(tester, 'Entrar');
    expect(router.routeInformationProvider.value.uri.path, '/shell');
    expect(repo.received, [_short]);
  });

  testWidgets('camera discards unrelated links and canje publishes the session',
      (tester) async {
    final repo = _FakePairing();
    final scans = StreamController<String>.broadcast();
    addTearDown(scans.close);
    final container = await _mount(tester, _signIn, repo,
        camera: (_, detect) => _StreamCamera(scans.stream, detect));
    await _tap(tester, 'Abrir cámara');
    scans.add('https://example.invalid');
    await tester.pumpAndSettle();
    expect(repo.received, isEmpty);
    expect(find.textContaining('Ese QR no es de AgeCare'), findsOneWidget);
    scans.add(_link);
    scans.add(_link);
    await tester.pumpAndSettle();
    expect(repo.received, [_secret]);
    expect(container.read(sessionProvider).valueOrNull?.isAssisted, isTrue);
    expect(container.read(sessionProvider).valueOrNull?.emailVerified, isFalse);
  });

  testWidgets('camera denied leads to a 12-digit numeric field',
      (tester) async {
    final repo = _FakePairing();
    await _mount(tester, _signIn, repo,
        camera: (_, __) => const PairingCameraProblem(permissionDenied: true));
    await _tap(tester, 'Abrir cámara');
    expect(find.textContaining('La cámara está desactivada'), findsOneWidget);
    await _tap(tester, 'Prefiero escribir el código');
    final field = find.byKey(const Key('pairing-code-field'));
    expect(tester.widget<TextField>(field).keyboardType, TextInputType.number);
    await tester.enterText(field, '1234');
    await _tap(tester, 'Entrar');
    expect(repo.received, isEmpty);
    expect(find.text('Escribe los 12 dígitos del código.'), findsOneWidget);
    await tester.enterText(field, '0123 4567 8901');
    await _tap(tester, 'Entrar');
    expect(repo.received, [_short]);
  });

  for (final (failure, message) in [
    (
      _error(400, 'INVALID_PAIRING'),
      'Pide a tu familia que genere un código nuevo.'
    ),
    (_error(429, 'RATE_LIMITED'), 'Demasiados intentos, espera unos minutos.'),
    (ApiException.network(), 'Sin conexión.'),
    (
      _error(404, 'PAIRING_DISABLED'),
      'El acceso con código no está disponible'
    ),
  ]) {
    testWidgets('redeem displays ${failure.code} without raw errors',
        (tester) async {
      final repo = _FakePairing()..redeemError = failure;
      await _mount(tester, _signIn, repo);
      await _tap(tester, 'Prefiero escribir el código');
      await tester.enterText(
          find.byKey(const Key('pairing-code-field')), _short);
      await _tap(tester, 'Entrar');
      expect(find.textContaining(message), findsOneWidget);
      expect(find.textContaining('raw test error'), findsNothing);
    });
  }

  for (final size in const [Size(360, 740), Size(800, 1280), Size(1280, 800)]) {
    testWidgets('owner and sign-in fit ${size.width} at 200%', (tester) async {
      await _mount(tester, _owner, _FakePairing(), size: size, scale: 2);
      await _tap(tester, 'Generar código');
      await tester.scrollUntilVisible(find.byType(QrImageView), 150,
          scrollable: find.byType(Scrollable).first);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await _mount(tester, _signIn, _FakePairing(),
          size: size,
          scale: 2,
          camera: (_, __) =>
              const PairingCameraProblem(permissionDenied: true));
      await _tap(tester, 'Abrir cámara');
      expect(find.text('Apunta la cámara al código que te muestra tu familia'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      await _tap(tester, 'Prefiero escribir el código');
      expect(find.byKey(const Key('pairing-code-field')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'assisted profile and More omit the synthetic address and email flow',
      (tester) async {
    await _mount(tester, const AccountScreen(), _FakePairing(),
        user: _assisted);
    expect(find.text(_assisted.email), findsNothing);
    expect(find.text('Confirma tu correo para continuar'), findsNothing);
    expect(find.byKey(const Key('logout')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await _mount(tester, const MoreScreen(), _FakePairing(), user: _assisted);
    expect(find.text('Perfil y sesión'), findsOneWidget);
    expect(find.text('Aceptar invitación'), findsNothing);
  });
}

ApiException _error(int status, String code) =>
    ApiException(statusCode: status, code: code, message: 'raw test error');
