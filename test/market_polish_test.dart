import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/core/providers/core_providers.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/marketplace/market_controller.dart';
import 'package:agecare_app/features/marketplace/professional_photo.dart';
import 'package:agecare_app/features/marketplace/market_visuals.dart';
import 'package:agecare_app/features/marketplace/market_screen.dart';
import 'package:agecare_app/core/theme/app_theme.dart';
import 'package:agecare_app/features/marketplace/plan_comparison.dart';
import 'package:agecare_app/features/marketplace/caregiver_plan_screen.dart';
import 'package:agecare_app/features/settings/more_screen.dart';
import 'package:agecare_app/features/photos/photos_panel.dart'
    show photoPickerProvider;
import 'package:agecare_app/core/domain/enums.dart';
import 'console_integration_test.dart' show mount;
import 'marketplace_test.dart' show FakeMarket, FamilySession, CaregiverSession;
import 'photos_test.dart' show png;

class ProfileRepo extends FakeMarket {
  bool exists = false, lostReply = false;
  Object? readError;
  @override
  Future<Map<String, dynamic>> read(
      String path, Map<String, dynamic> q, CancelToken c) async {
    if (path.contains('/assets/avatar')) {
      if (!exists) {
        throw const ApiException(
            statusCode: 404, code: 'NOT_FOUND', message: 'Sin foto');
      }
      return {'media_type': 'image/jpeg', 'content_base64': base64Encode(png)};
    }
    if (readError != null) {
      throw readError!;
    }
    return result;
  }

  @override
  Future<Map<String, dynamic>> write(String method, String path,
      Map<String, dynamic> data, CancelToken c) async {
    writes.add((method, path, Map.of(data)));
    exists = method == 'PUT';
    if (lostReply) {
      lostReply = false;
      throw ApiException.network();
    }
    return {};
  }
}

Future<void> press(WidgetTester t, Finder f) async {
  if (f.evaluate().isEmpty) {
    await t.scrollUntilVisible(f, 160,
        scrollable: find.byType(Scrollable).first);
  }
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

const listing = <String, dynamic>{
  'caregiver_id': 'qa',
  'display_name': 'Ana Persona de Prueba',
  'commune': 'Comuna QA',
  'services': 'Cuidados y acompañamiento declarados',
  'availability': 'Mañana y tarde, según coordinación',
  'years_experience': 5,
  'rating_average': 4.5,
  'review_count': 3,
  'featured': true,
  'has_avatar': true
};
void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;

  testWidgets('catálogo y ficha a 360x640 al 200% mantienen contacto accesible',
      (t) async {
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final repo = ProfileRepo()
      ..result = {
        'items': [
          {
            ...listing,
            'has_avatar': false,
            'services': 'Compañía, Traslados;Apoyo\nCaminatas',
            'introduction':
                'Cuidadora de prueba con experiencia acompañando a familias.'
          },
        ]
      };
    await t.pumpWidget(ProviderScope(
        overrides: [
          sessionProvider.overrideWith(FamilySession.new),
          marketRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(highContrast: true),
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(2),
                highContrast: true,
              ),
              child: child!),
          home: const MarketScreen(),
        )));
    await t.pumpAndSettle();
    await press(t, find.text('Ver perfil'));
    final contact = find.byKey(const Key('contact-qa'));
    expect(contact.hitTestable(), findsOneWidget);
    expect(t.getSize(contact).height, greaterThanOrEqualTo(48));
    await t.scrollUntilVisible(find.text('Caminatas'), 190,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Caminatas'), findsOneWidget);
    expect(contact.hitTestable(), findsOneWidget);
    await press(t, contact);
    expect(find.byKey(const Key('market-message')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'progreso se actualiza con campos válidos y la vista previa comparte tarjeta',
      (t) async {
    final repo = ProfileRepo();
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
      child: MarketProfileForm(
          initial: const {},
          busy: false,
          repository: repo,
          onDirty: () {},
          onSave: (_) async {}),
    ))));
    expect(find.text('Perfil: 1 de 6 campos completos'), findsOneWidget);
    final name = find.byKey(const Key('market-profile-display_name'));
    await t.enterText(name, 'Ana QA');
    await t.pump();
    expect(find.text('Perfil: 2 de 6 campos completos'), findsOneWidget);
    await press(t, find.text('Vista previa: así te ven las familias'));
    expect(find.byType(CaregiverCard), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(CaregiverCard), matching: find.text('Ana QA')),
        findsOneWidget);
    expect(repo.writes, isEmpty);
  });
  testWidgets('M1 familiar no puede administrar el avatar profesional',
      (t) async {
    final repo = ProfileRepo();
    await mount(
        t,
        ProfessionalPhotoEditor(
            repository: repo, path: '/profile/assets/avatar', name: 'Ana QA'),
        (_) => {},
        overrides: [sessionProvider.overrideWith(FamilySession.new)]);
    expect(find.text('Elegir de galería'), findsNothing);
    expect(repo.writes, isEmpty);
  });
  testWidgets(
      'M1 confirmar consentimiento, respuesta perdida reintenta igual y quitar',
      (t) async {
    final repo = ProfileRepo()..lostReply = true;
    await mount(
        t,
        ProfessionalPhotoEditor(
            repository: repo, path: '/profile/assets/avatar', name: 'Ana QA'),
        (_) => {},
        overrides: [
          sessionProvider.overrideWith(CaregiverSession.new),
          photoPickerProvider.overrideWithValue(({destination}) async => png)
        ]);
    await press(t, find.text('Elegir de galería'));
    expect(
        t
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Guardar foto'))
            .onPressed,
        isNull);
    await press(t, find.byType(CheckboxListTile));
    await press(t, find.widgetWithText(FilledButton, 'Guardar foto'));
    expect(repo.writes.length, 1);
    expect(find.text('Vista previa de la foto elegida'), findsOneWidget);
    await press(t, find.text('Reintentar misma foto'));
    expect(repo.writes.length, 2);
    expect(repo.writes[0].$1, repo.writes[1].$1);
    expect(repo.writes[0].$2, repo.writes[1].$2);
    expect(repo.writes[0].$3, repo.writes[1].$3);
    expect(repo.writes.first.$3['share_with_families'], true);
    await press(t, find.text('Quitar foto de perfil'));
    await press(t, find.widgetWithText(FilledButton, 'Quitar foto'));
    expect(repo.writes.last.$1, 'DELETE');
    expect(repo.exists, false);
    expect(find.text('Foto quitada.'), findsOneWidget);
  });
  testWidgets('M1 cámara denegada conserva foto y luego permite seleccionar',
      (t) async {
    final repo = ProfileRepo()..exists = true;
    var denied = true;
    await mount(
        t,
        ProfessionalPhotoEditor(
            repository: repo, path: '/profile/assets/avatar', name: 'Ana QA'),
        (_) => {},
        overrides: [
          sessionProvider.overrideWith(CaregiverSession.new),
          professionalCameraProvider.overrideWithValue(() async {
            if (denied) {
              throw PlatformException(code: 'camera_access_denied');
            }
            return png;
          })
        ]);
    await press(t, find.text('Tomar foto con cámara'));
    expect(find.byType(Image), findsOneWidget);
    expect(repo.writes, isEmpty);
    expect(find.textContaining('revisa permisos'), findsOneWidget);
    denied = false;
    await press(t, find.text('Tomar foto con cámara'));
    expect(find.text('Vista previa de la foto elegida'), findsOneWidget);
  });
  test('M1 DELETE 204 se interpreta como éxito', () async {
    final dio = Dio();
    dio.interceptors.add(InterceptorsWrapper(
        onRequest: (r, h) =>
            h.resolve(Response(requestOptions: r, statusCode: 204))));
    final container = ProviderContainer(overrides: [
      apiClientProvider.overrideWithValue(ApiClient(dioClient: dio))
    ]);
    addTearDown(container.dispose);
    expect(
        await container
            .read(marketRepositoryProvider)
            .write('DELETE', '/profile/assets/avatar', {}, CancelToken()),
        isEmpty);
  });
  testWidgets(
      'M2 tarjeta real a 360 px y texto 200%, estrellas, foto y acciones',
      (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    var opened = 0, contacts = 0;
    final repo = ProfileRepo()..exists = true;
    await t.pumpWidget(MaterialApp(
        home: MediaQuery(
            data: const MediaQueryData(
                size: Size(360, 800), textScaler: TextScaler.linear(2)),
            child: Scaffold(
                body: SingleChildScrollView(
                    child: CaregiverCard(
                        item: listing,
                        repository: repo,
                        open: () => opened++,
                        contact: () => contacts++))))));
    await t.pumpAndSettle();
    expect(find.text('Destacada'), findsOneWidget);
    expect(find.text('4.50 de 5 · 3 reseñas'), findsOneWidget);
    expect(find.byIcon(Icons.star_half), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    await press(t, find.text('Ver perfil'));
    await press(t, find.text('Contactar'));
    expect(opened, 1);
    expect(contacts, 1);
    expect(t.takeException(), isNull);
  });
  test('M2 error transitorio conserva catálogo y revocación lo retira',
      () async {
    final repo = ProfileRepo()
      ..result = {
        'items': [listing]
      };
    final c = MarketController(repo, caregiver: false);
    addTearDown(c.dispose);
    await c.load();
    repo.readError = ApiException.network();
    await c.load();
    expect(c.items.length, 1);
    expect(c.stale, true);
    repo.readError = const ApiException(
        statusCode: 403, code: 'DENIED', message: 'Acceso retirado');
    await c.load();
    expect(c.items, isEmpty);
    expect(c.denied, true);
  });
  testWidgets(
      'M3 comparativa contiene exactamente cinco funciones gratis y cuatro premium',
      (t) async {
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: PlanComparison()))));
    expect(PlanComparison.rows.length, 9);
    expect(find.text('Gratis: Incluido'), findsNWidgets(5));
    expect(find.text('Gratis: No incluido'), findsNWidgets(4));
    expect(find.text('Premium: Incluido'), findsNWidgets(9));
  });
  testWidgets(
      'M3 denegación premium confirmada retira resultados y avisa en contexto',
      (t) async {
    await mount(t, const CaregiverPlanScreen(), (r) {
      if (r.path.endsWith('/history')) {
        return {
          'items': [
            {'date': '2026-12-02', 'text': 'Registro propio previo'}
          ],
          'has_more': false
        };
      }
      if (r.path.endsWith('/offers')) {
        return 402;
      }
      return {
        'plan': 'premium',
        'features': {'extended_reports': true, 'job_offers': true}
      };
    }, overrides: [sessionProvider.overrideWith(CaregiverSession.new)]);
    await press(t, find.widgetWithText(OutlinedButton, 'Historial extendido'));
    await t.scrollUntilVisible(find.text('Registro propio previo'), 160,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Registro propio previo'), findsOneWidget);
    await t.drag(find.byType(Scrollable).first, const Offset(0, 900));
    await t.pumpAndSettle();
    await press(t, find.widgetWithText(OutlinedButton, 'Ofertas de trabajo'));
    expect(
        find.descendant(
            of: find.byType(SnackBar),
            matching: find.textContaining('Disponible con el plan premium')),
        findsOneWidget);
    expect(find.text('Registro propio previo'), findsNothing);
    expect(find.text('Plan premium'), findsNothing);
  });
  for (final role in [RoleType.caregiver, RoleType.family]) {
    testWidgets('M3 acceso Mi plan en Más según rol $role', (t) async {
      await mount(
          t, const MoreScreen(), (_) => {'plan': 'free', 'features': {}},
          overrides: [
            sessionProvider.overrideWith(role == RoleType.caregiver
                ? CaregiverSession.new
                : FamilySession.new)
          ]);
      if (role == RoleType.caregiver) {
        await press(t, find.text('Mi plan'));
        expect(find.text('Plan gratis'), findsOneWidget);
      } else {
        expect(find.text('Mi plan'), findsNothing);
      }
    });
  }
}
