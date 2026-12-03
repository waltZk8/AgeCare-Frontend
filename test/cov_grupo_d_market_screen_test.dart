import 'dart:async';

import 'package:agecare_app/core/diagnostics/usage_events.dart';
import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/core/providers/core_providers.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/marketplace/caregiver_plan_screen.dart';
import 'package:agecare_app/features/marketplace/market_controller.dart';
import 'package:agecare_app/features/marketplace/market_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Repositorio de prueba por ruta: cada ruta devuelve su respuesta guionada.
class _Market implements MarketRepository {
  final reads = <(String, Map<String, dynamic>)>[];
  final writes = <(String, String, Map<String, dynamic>)>[];
  final feeds = <String, Object>{};
  Object? writeFailure;
  Map<String, dynamic> writeResult = {'inquiry_id': 'inq-1'};

  int readsOf(String path) => reads.where((call) => call.$1 == path).length;

  @override
  Future<Map<String, dynamic>> read(
      String path, Map<String, dynamic> query, CancelToken cancel) async {
    reads.add((path, Map.of(query)));
    final feed = feeds[path];
    if (feed is Map<String, dynamic>) return Map<String, dynamic>.of(feed);
    if (feed != null) throw feed;
    throw const ApiException(
        statusCode: 404, code: 'NOT_FOUND', message: 'No existe');
  }

  @override
  Future<Map<String, dynamic>> write(String method, String path,
      Map<String, dynamic> data, CancelToken cancel) async {
    writes.add((method, path, Map.of(data)));
    final failure = writeFailure;
    if (failure != null) throw failure;
    return writeResult;
  }
}

class _RoleSession extends SessionController {
  _RoleSession(this.role);
  final RoleType role;
  @override
  Future<SessionUser?> build() async => SessionUser(
      id: 'u-${role.name}',
      fullName: 'Persona ficticia',
      email: 'qa@example.invalid',
      profile: role,
      emailVerified: true);
}

const _ana = <String, dynamic>{
  'caregiver_id': 'qa',
  'display_name': 'Ana Persona de Prueba',
  'commune': 'Comuna QA',
  'services': 'Cuidados declarados',
  'introduction': 'Texto de presentación ficticio',
  'years_experience': 5,
  'featured': true,
};

const _luis = <String, dynamic>{
  'caregiver_id': 'lu',
  'display_name': 'Luis Persona de Prueba',
  'commune': 'Otra comuna',
  'services': 'Acompañamiento',
  'existing_inquiry': {'inquiry_id': 'inq-9'},
};

Map<String, dynamic> _conversation(
        {String status = 'responded',
        bool accept = false,
        bool reopen = false,
        int version = 4}) =>
    {
      'items': [
        {'is_mine': true, 'text': 'Hola, necesito apoyo'},
        {
          'is_mine': false,
          'author_name': 'Ana Persona de Prueba',
          'text': 'Claro, conversemos'
        },
      ],
      'status': status,
      'version': version,
      'can_accept': accept,
      'can_reopen': reopen,
    };

Map<String, dynamic> _profile({String? review = 'pending', int version = 4}) =>
    {
      'profile': {
        'display_name': 'Ana QA',
        'commune': 'Santiago',
        'introduction': 'Presentación de prueba',
        'services': 'Acompañamiento',
        'availability': 'A convenir',
        'years_experience': 3,
        'published': false,
        'version': version,
        'caregiver_id': 'cg-1',
        'review_status': review,
      }
    };

late GoRouter _router;

Future<void> _mount(WidgetTester t, _Market repo,
    {RoleType role = RoleType.family,
    double width = 800,
    double textScale = 1}) async {
  t.view.physicalSize = Size(width, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final dio = Dio();
  dio.interceptors.add(InterceptorsWrapper(
      onRequest: (request, handler) => handler.resolve(Response(
          requestOptions: request,
          statusCode: 200,
          data: {'plan': 'free', 'features': <String, dynamic>{}}))));
  final client = ApiClient(dioClient: dio);
  addTearDown(client.dispose);
  _router = GoRouter(initialLocation: '/inicio', routes: [
    GoRoute(
        path: '/inicio',
        builder: (_, __) => const Scaffold(body: Text('Pantalla de inicio'))),
    GoRoute(path: '/mercado', builder: (_, __) => const MarketScreen()),
    GoRoute(
        path: '/marketplace/caregivers/:id/reviews',
        builder: (context, state) => Scaffold(
            body: Column(children: [
              Text('Reseñas de ${state.pathParameters['id']}'),
              TextButton(
                  onPressed: () => context.pop(),
                  child: const Text('Cerrar reseñas')),
            ]))),
  ]);
  await t.pumpWidget(ProviderScope(
    overrides: [
      sessionProvider.overrideWith(() => _RoleSession(role)),
      marketRepositoryProvider.overrideWithValue(repo),
      usageEnabledProvider.overrideWithValue(false),
      apiClientProvider.overrideWithValue(client),
    ],
    child: MaterialApp.router(
      routerConfig: _router,
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!),
    ),
  ));
  await t.pumpAndSettle();
  unawaited(_router.push<void>('/mercado'));
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

Finder get _back => find.byTooltip('Volver');

void main() {
  test('marketStatus traduce cada estado y usa un texto neutro si no lo conoce',
      () {
    expect(marketStatus('pending'), 'Pendiente');
    expect(marketStatus('responded'), 'Respondida');
    expect(marketStatus('accepted'), 'Aceptada');
    expect(marketStatus('discarded'), 'Cerrada');
    expect(marketStatus('otro'), 'Sin estado disponible');
    expect(marketStatus(null), 'Sin estado disponible');
  });

  test('reviewStatusMessage describe cada estado de revisión y calla si no',
      () {
    expect(reviewStatusMessage('pending'), contains('en revisión'));
    expect(reviewStatusMessage('approved'), contains('aprobado'));
    expect(reviewStatusMessage('suspended'), contains('suspendido'));
    expect(reviewStatusMessage('removed'), contains('retirado por moderación'));
    expect(reviewStatusMessage('desconocido'), isNull);
    expect(reviewStatusMessage(null), isNull);
  });

  testWidgets('un perfil que no es familiar ni cuidador solo ve el aviso',
      (t) async {
    final repo = _Market();
    await _mount(t, repo, role: RoleType.elder);
    expect(find.text('Este apartado está disponible para Familiar y Cuidador.'),
        findsOneWidget);
    expect(repo.reads, isEmpty);
  });

  testWidgets('la búsqueda envía el texto limpio por teclado y por el botón',
      (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {
        'items': [_ana]
      };
    await _mount(t, repo);
    expect(repo.reads.single.$2, {'page': 1, 'q': ''});
    await t.enterText(find.byKey(const Key('market-search')), '  Ñuñoa ');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(repo.reads.last.$2, {'page': 1, 'q': 'Ñuñoa'});
    await t.enterText(find.byKey(const Key('market-search')), 'Providencia');
    await _tap(t, find.widgetWithText(ElevatedButton, 'Buscar'));
    expect(repo.reads.last.$2, {'page': 1, 'q': 'Providencia'});
    expect(find.text('Ana Persona de Prueba'), findsOneWidget);
  });

  testWidgets('sin resultados ofrece limpiar la búsqueda y consulta de nuevo',
      (t) async {
    final repo = _Market()..feeds['/caregivers'] = {'items': []};
    await _mount(t, repo);
    expect(find.text('Aún no encontramos perfiles'), findsOneWidget);
    await t.enterText(find.byKey(const Key('market-search')), 'zzz');
    await _tap(t, find.text('Limpiar búsqueda'));
    final field = t.widget<TextField>(find.byKey(const Key('market-search')));
    expect(field.controller!.text, isEmpty);
    expect(repo.reads.last.$2['q'], '');
    expect(repo.readsOf('/caregivers'), 2);
  });

  testWidgets('el perfil público muestra secciones y Volver regresa al listado',
      (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {
        'items': [_ana]
      };
    await _mount(t, repo);
    await _tap(t, find.text('Ver perfil'));
    expect(find.text('Perfil de servicios'), findsOneWidget);
    expect(find.text('Texto de presentación ficticio'), findsOneWidget);
    expect(find.text('5 años'), findsOneWidget);
    // Servicios sí viene; disponibilidad no: se declara sin información.
    expect(find.text('Sin información'), findsOneWidget);
    expect(find.text('Destacada'), findsOneWidget);
    expect(find.text('Encuentra apoyo para tu familia'), findsNothing);
    await _tap(t, _back);
    expect(find.text('Encuentra apoyo para tu familia'), findsOneWidget);
    expect(find.text('Pantalla de inicio'), findsNothing);
    await _tap(t, _back);
    expect(find.text('Pantalla de inicio'), findsOneWidget);
  });

  testWidgets('Ver reseñas abre la ruta de reseñas y recarga el catálogo',
      (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {
        'items': [_ana]
      };
    await _mount(t, repo);
    await _tap(t, find.text('Ver perfil'));
    await _tap(t, find.text('Ver reseñas'));
    expect(find.text('Reseñas de qa'), findsOneWidget);
    await t.tap(find.text('Cerrar reseñas'));
    await t.pumpAndSettle();
    expect(find.text('Perfil de servicios'), findsOneWidget);
    expect(repo.readsOf('/caregivers'), 2);
  });

  testWidgets('Enviar consulta desde el perfil abre una consulta nueva',
      (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {
        'items': [_ana]
      };
    await _mount(t, repo);
    await _tap(t, find.text('Ver perfil'));
    await _tap(t, find.byKey(const Key('contact-qa')));
    expect(find.text('Nueva consulta'), findsOneWidget);
    expect(find.byKey(const Key('market-message')), findsOneWidget);
    expect(repo.writes, isEmpty);
  });

  testWidgets('el perfil con consulta previa ofrece Ver conversación',
      (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {
        'items': [_luis]
      }
      ..feeds['/inquiries/inq-9/messages'] = _conversation();
    await _mount(t, repo);
    await _tap(t, find.text('Ver perfil'));
    expect(find.text('Ver conversación'), findsOneWidget);
    await _tap(t, find.text('Ver conversación'));
    expect(find.text('Conversación · Respondida'), findsOneWidget);
    expect(repo.writes, isEmpty);
  });

  testWidgets('Contactar sin consulta previa exige texto y luego envía una vez',
      (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {
        'items': [_ana]
      }
      ..feeds['/inquiries/inq-1/messages'] = _conversation();
    await _mount(t, repo);
    await _tap(t, find.byKey(const Key('contact-qa')));
    expect(find.text('Nueva consulta'), findsOneWidget);
    await _tap(t, find.byKey(const Key('market-send')));
    expect(find.text('Escribe un mensaje de hasta 2000 caracteres.'),
        findsOneWidget);
    expect(repo.writes, isEmpty);

    await t.enterText(
        find.byKey(const Key('market-message')), '  Hola, necesito apoyo ');
    await t.pumpAndSettle();
    await _tap(t, find.byKey(const Key('market-send')));
    final (method, path, body) = repo.writes.single;
    expect(method, 'POST');
    expect(path, '/inquiries');
    expect(body['text'], 'Hola, necesito apoyo');
    expect(body['caregiver_id'], 'qa');
    expect(body['client_id'], isNotEmpty);
    expect(find.text('Conversación · Respondida'), findsOneWidget);
    expect(find.text('Tú'), findsOneWidget);
    expect(find.text('Claro, conversemos'), findsOneWidget);
    final field = t.widget<TextField>(find.byKey(const Key('market-message')));
    expect(field.controller!.text, isEmpty);
  });

  testWidgets('Contactar con consulta previa abre la conversación sin escribir',
      (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {
        'items': [_luis]
      }
      ..feeds['/inquiries/inq-9/messages'] = _conversation();
    await _mount(t, repo);
    await _tap(t, find.byKey(const Key('contact-lu')));
    expect(repo.readsOf('/inquiries/inq-9/messages'), 1);
    expect(find.text('Ana Persona de Prueba'), findsOneWidget);
    expect(repo.writes, isEmpty);
    expect(find.text('Nueva consulta'), findsNothing);
  });

  testWidgets('la bandeja lista consultas con su estado y abre una',
      (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {'items': []}
      ..feeds['/inquiries'] = {
        'items': [
          {'inquiry_id': 'i1', 'other_name': 'Marta QA', 'status': 'pending'},
          {'inquiry_id': 'i2', 'status': 'responded'},
          {'inquiry_id': 'i3', 'other_name': 'Pedro QA', 'status': 'raro'},
        ]
      }
      ..feeds['/inquiries/i1/messages'] = _conversation(status: 'pending');
    await _mount(t, repo);
    await _tap(t, find.byKey(const Key('market-inbox')));
    expect(find.text('Marta QA'), findsOneWidget);
    expect(find.text('Pendiente'), findsOneWidget);
    expect(find.text('Integrante'), findsOneWidget);
    expect(find.text('Respondida'), findsOneWidget);
    expect(find.text('Sin estado disponible'), findsOneWidget);
    await _tap(t, find.byKey(const Key('inquiry-i1')));
    expect(find.text('Conversación · Pendiente'), findsOneWidget);
  });

  testWidgets('una bandeja vacía lo dice y no inventa consultas', (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {'items': []}
      ..feeds['/inquiries'] = {'items': []};
    await _mount(t, repo);
    await _tap(t, find.byKey(const Key('market-inbox')));
    expect(find.text('Todavía no tienes consultas.'), findsOneWidget);
  });

  testWidgets('aceptar pide confirmación y solo escribe al confirmar',
      (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {'items': []}
      ..feeds['/inquiries'] = {
        'items': [
          {'inquiry_id': 'i1', 'other_name': 'Marta QA', 'status': 'responded'}
        ]
      }
      ..feeds['/inquiries/i1/messages'] =
          _conversation(accept: true, version: 7);
    await _mount(t, repo);
    await _tap(t, find.byKey(const Key('market-inbox')));
    await _tap(t, find.byKey(const Key('inquiry-i1')));
    await _tap(t, find.text('Aceptar consulta'));
    expect(find.text('Aceptar esta consulta'), findsOneWidget);
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect(repo.writes, isEmpty);

    await _tap(t, find.text('Aceptar consulta'));
    await t.tap(find.text('Confirmar'));
    await t.pumpAndSettle();
    final (method, path, body) = repo.writes.single;
    expect(method, 'PATCH');
    expect(path, '/inquiries/i1');
    expect(body, {'status': 'accepted', 'version': 7});
    expect(find.text('Cambios guardados.'), findsOneWidget);
  });

  testWidgets('reabrir una consulta aceptada confirma y la deja pendiente',
      (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {
        'items': [_luis]
      }
      ..feeds['/inquiries/inq-9/messages'] =
          _conversation(status: 'accepted', reopen: true, version: 2);
    await _mount(t, repo);
    await _tap(t, find.byKey(const Key('contact-lu')));
    // Una consulta aceptada está cerrada: no hay compositor ni "Cerrar".
    expect(find.byKey(const Key('market-message')), findsNothing);
    expect(find.text('Cerrar consulta'), findsNothing);
    await _tap(t, find.text('Reabrir consulta'));
    expect(find.text('Reabrir la consulta'), findsOneWidget);
    await t.tap(find.text('Confirmar'));
    await t.pumpAndSettle();
    expect(repo.writes.single.$3, {'status': 'pending', 'version': 2});
  });

  testWidgets('cerrar la consulta confirma y envía el estado descartado',
      (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {
        'items': [_luis]
      }
      ..feeds['/inquiries/inq-9/messages'] = _conversation(version: 3);
    await _mount(t, repo);
    await _tap(t, find.byKey(const Key('contact-lu')));
    await _tap(t, find.text('Cerrar consulta'));
    expect(find.text('Cerrar la consulta'), findsOneWidget);
    await t.tap(find.text('Confirmar'));
    await t.pumpAndSettle();
    expect(repo.writes.single.$3, {'status': 'discarded', 'version': 3});
  });

  testWidgets('el borrador sin enviar pide decidir antes de salir',
      (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {
        'items': [_ana]
      }
      ..feeds['/inquiries'] = {'items': []};
    await _mount(t, repo);
    await _tap(t, find.byKey(const Key('contact-qa')));
    await t.enterText(find.byKey(const Key('market-message')), 'Borrador QA');
    await t.pumpAndSettle();

    await _tap(t, _back);
    expect(find.text('Hay un mensaje o cambios sin confirmar'), findsOneWidget);
    await t.tap(find.text('Seguir aquí'));
    await t.pumpAndSettle();
    expect(find.text('Nueva consulta'), findsOneWidget);
    expect(
        t
            .widget<TextField>(find.byKey(const Key('market-message')))
            .controller!
            .text,
        'Borrador QA');

    await _tap(t, _back);
    await t.tap(find.text('Descartar y continuar'));
    await t.pumpAndSettle();
    expect(find.text('Nueva consulta'), findsNothing);
    expect(find.text('Todavía no tienes consultas.'), findsOneWidget);
    expect(repo.writes, isEmpty);
  });

  testWidgets('el botón atrás del sistema también protege el borrador',
      (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {
        'items': [_ana]
      };
    await _mount(t, repo);
    await _tap(t, find.byKey(const Key('contact-qa')));
    await t.enterText(find.byKey(const Key('market-message')), 'Borrador QA');
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Hay un mensaje o cambios sin confirmar'), findsOneWidget);
    await t.tap(find.text('Seguir aquí'));
    await t.pumpAndSettle();
    expect(find.text('Nueva consulta'), findsOneWidget);
  });

  testWidgets('los botones principales cambian entre catálogo y bandeja',
      (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {
        'items': [_ana]
      }
      ..feeds['/inquiries'] = {'items': []};
    await _mount(t, repo);
    await _tap(t, find.byKey(const Key('market-inbox')));
    expect(find.text('Encuentra apoyo para tu familia'), findsNothing);
    await _tap(t, find.widgetWithText(OutlinedButton, 'Buscar cuidadores'));
    expect(find.text('Encuentra apoyo para tu familia'), findsOneWidget);
    expect(repo.readsOf('/caregivers'), 2);
  });

  testWidgets('con texto muy grande en pantalla angosta el título se acorta',
      (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {
        'items': [_ana]
      };
    await _mount(t, repo, width: 400, textScale: 2);
    expect(find.text('Cuidadoras'), findsOneWidget);
    expect(find.text('Cuidadoras y cuidadores'), findsNothing);
    await _tap(t, find.text('Ver perfil'));
    expect(find.text('Perfil'), findsOneWidget);
    expect(find.text('Perfil de servicios'), findsNothing);
  });

  testWidgets('volver a la app recarga solo si no hay un borrador en curso',
      (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {
        'items': [_ana, _luis]
      }
      ..feeds['/inquiries/inq-9/messages'] = _conversation();
    await _mount(t, repo);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(repo.readsOf('/caregivers'), 2);

    await _tap(t, find.byKey(const Key('contact-lu')));
    await t.enterText(find.byKey(const Key('market-message')), 'Sin enviar');
    await t.pumpAndSettle();
    final before = repo.readsOf('/inquiries/inq-9/messages');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(repo.readsOf('/inquiries/inq-9/messages'), before);
  });

  testWidgets('la paginación pide la página siguiente y la anterior',
      (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {
        'items': [_ana],
        'has_more': true
      };
    await _mount(t, repo);
    expect(find.text('Página 1'), findsOneWidget);
    expect(
        t
            .widget<TextButton>(
                find.widgetWithText(TextButton, 'Página anterior'))
            .onPressed,
        isNull);
    await _tap(t, find.text('Página siguiente'));
    expect(find.text('Página 2'), findsOneWidget);
    await _tap(t, find.text('Página anterior'));
    expect(find.text('Página 1'), findsOneWidget);
    expect(repo.reads.map((call) => call.$2['page']), [1, 2, 1]);
  });

  testWidgets('un error de red muestra el mensaje y permite reintentar',
      (t) async {
    final repo = _Market()..feeds['/caregivers'] = ApiException.network();
    await _mount(t, repo);
    expect(find.textContaining('No pudimos conectar'), findsOneWidget);
    repo.feeds['/caregivers'] = {
      'items': [_ana]
    };
    await _tap(t, find.text('Reintentar consulta'));
    expect(find.textContaining('No pudimos conectar'), findsNothing);
    expect(find.text('Ana Persona de Prueba'), findsOneWidget);
  });

  testWidgets('un permiso retirado al enviar borra el borrador y el compositor',
      (t) async {
    final repo = _Market()
      ..feeds['/caregivers'] = {
        'items': [_ana]
      }
      ..writeFailure = const ApiException(
          statusCode: 403, code: 'FORBIDDEN', message: 'Sin permiso ahora');
    await _mount(t, repo);
    await _tap(t, find.byKey(const Key('contact-qa')));
    await t.enterText(find.byKey(const Key('market-message')), 'Mensaje QA');
    await t.pumpAndSettle();
    await _tap(t, find.byKey(const Key('market-send')));
    expect(find.text('Sin permiso ahora'), findsOneWidget);
    expect(find.byKey(const Key('market-message')), findsNothing);
    expect(find.text('Reintentar consulta'), findsNothing);
    expect(repo.writes, hasLength(1));
  });

  testWidgets('el cuidador edita su perfil, lo guarda con la versión y ve el '
      'estado de revisión', (t) async {
    final repo = _Market()..feeds['/profile'] = _profile();
    await _mount(t, repo, role: RoleType.caregiver);
    expect(find.textContaining('Tu perfil está en revisión'), findsOneWidget);
    expect(find.text('Añadir foto de perfil'), findsOneWidget);
    final intro = find.byKey(const Key('market-profile-introduction'));
    await t.ensureVisible(intro);
    await t.enterText(intro, 'Nueva presentación ficticia');
    await t.pumpAndSettle();
    await _tap(t, find.byType(SwitchListTile));
    await _tap(t, find.byKey(const Key('market-profile-save')));
    final (method, path, body) = repo.writes.single;
    expect(method, 'PUT');
    expect(path, '/profile');
    expect(body['introduction'], 'Nueva presentación ficticia');
    expect(body['published'], true);
    expect(body['version'], 4);
    expect(body['years_experience'], 3);
    expect(find.text('Cambios guardados.'), findsOneWidget);
  });

  testWidgets('los años de experiencia fuera de rango no se envían',
      (t) async {
    final repo = _Market()..feeds['/profile'] = _profile();
    await _mount(t, repo, role: RoleType.caregiver);
    final years = find.byKey(const Key('market-profile-years_experience'));
    await t.ensureVisible(years);
    await t.enterText(years, '99');
    await t.pumpAndSettle();
    await _tap(t, find.byKey(const Key('market-profile-save')));
    expect(find.text('Ingresa un número entre 0 y 60'), findsOneWidget);
    expect(repo.writes, isEmpty);
  });

  testWidgets('el cuidador con cambios sin guardar confirma antes de actualizar',
      (t) async {
    final repo = _Market()..feeds['/profile'] = _profile(review: 'approved');
    await _mount(t, repo, role: RoleType.caregiver);
    expect(find.textContaining('aprobado y visible'), findsOneWidget);
    final name = find.byKey(const Key('market-profile-display_name'));
    await t.ensureVisible(name);
    await t.enterText(name, 'Otro nombre');
    await t.pumpAndSettle();
    final loads = repo.readsOf('/profile');
    await _tap(t, find.byTooltip('Actualizar consultas'));
    expect(find.text('Hay un mensaje o cambios sin confirmar'), findsOneWidget);
    await t.tap(find.text('Seguir aquí'));
    await t.pumpAndSettle();
    expect(repo.readsOf('/profile'), loads);
    await _tap(t, find.byTooltip('Actualizar consultas'));
    await t.tap(find.text('Descartar y continuar'));
    await t.pumpAndSettle();
    expect(repo.readsOf('/profile'), loads + 1);
  });

  testWidgets('el cuidador abre sus reseñas y su plan desde el perfil',
      (t) async {
    final repo = _Market()..feeds['/profile'] = _profile(review: null);
    await _mount(t, repo, role: RoleType.caregiver);
    expect(find.textContaining('Tu perfil'), findsNothing);
    await _tap(t, find.text('Ver mis reseñas'));
    expect(find.text('Reseñas de cg-1'), findsOneWidget);
    await t.tap(find.text('Cerrar reseñas'));
    await t.pumpAndSettle();
    expect(repo.readsOf('/profile'), 2);

    await _tap(t, find.text('Mi plan de cuidadora'));
    expect(find.byType(CaregiverPlanScreen), findsOneWidget);
  });
}
