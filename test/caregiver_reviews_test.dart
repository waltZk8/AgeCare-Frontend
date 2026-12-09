import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_exception.dart';
import 'package:agecare_app/features/auth/domain/session_user.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/marketplace/caregiver_reviews_screen.dart';
import 'package:agecare_app/features/marketplace/market_controller.dart';
import 'package:agecare_app/features/marketplace/market_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'console_integration_test.dart' show mount;

class ReviewSession extends SessionController {
  ReviewSession(this.role);
  final RoleType role;
  @override
  Future<SessionUser?> build() async => SessionUser(
      id: 'owner',
      fullName: 'Cuenta QA',
      email: 'qa@example.invalid',
      profile: role,
      emailVerified: true);
}

class ReviewRepository implements MarketRepository {
  bool eligible = true, saved = false, failRefreshAfterSave = false;
  Object? readFailure, postFailure;
  final rows = <Map<String, dynamic>>[];
  final posts = <Map<String, dynamic>>[];
  final reads = <String>[];
  static const cg = '00000000-0000-4000-8000-000000000001';
  static const review = '00000000-0000-4000-8000-000000000002';
  Map<String, dynamic> record({bool byMe = false}) => {
        'id': review,
        'stars': 4,
        'comment': 'Opinión de prueba',
        'created_at': '2026-12-02T12:00:00Z',
        'by_me': byMe
      };
  @override
  Future<Map<String, dynamic>> read(
      String path, Map<String, dynamic> query, CancelToken cancel) async {
    reads.add(path);
    if (readFailure != null) throw readFailure!;
    if (path == '/caregivers') {
      return {
        'items': [
          {
            'caregiver_id': cg,
            'display_name': 'Cuidadora QA',
            'commune': 'Comuna QA',
            'introduction': 'Perfil de prueba',
            'services': 'Compañía',
            'availability': 'Mañanas',
            'years_experience': 3,
            'review_count': rows.length,
            'rating_average': rows.isEmpty ? null : 4.0
          }
        ],
        'has_more': false
      };
    }
    return {
      'items': rows,
      'has_more': false,
      'can_review': eligible && !saved,
      'already_reviewed': saved,
      'review_count': rows.length,
      'rating_average': rows.isEmpty ? null : 4.0
    };
  }

  @override
  Future<Map<String, dynamic>> write(String method, String path,
      Map<String, dynamic> data, CancelToken cancel) async {
    posts.add(Map.from(data));
    if (!saved) {
      saved = true;
      rows.add(record(byMe: true));
    }
    if (postFailure != null) throw postFailure!;
    if (failRefreshAfterSave) {
      readFailure = const ApiException(
          statusCode: 503, code: 'OFFLINE', message: 'No se pudo actualizar');
    }
    return record(byMe: true);
  }
}

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;
  Future<void> screen(WidgetTester t, ReviewRepository repo,
      {RoleType role = RoleType.family,
      Widget? child,
      Object? Function(RequestOptions)? api}) async {
    await mount(
        t,
        child ?? const CaregiverReviewsScreen(caregiverId: ReviewRepository.cg),
        api ?? (_) => {},
        overrides: [
          marketRepositoryProvider.overrideWithValue(repo),
          sessionProvider.overrideWith(() => ReviewSession(role))
        ]);
  }

  Future<void> fill(WidgetTester t) async {
    await t.tap(find.byType(DropdownButtonFormField<int>));
    await t.pumpAndSettle();
    await t.tap(find.text('4 de 5').last);
    await t.pumpAndSettle();
    await t.enterText(
        find.byKey(const Key('review-comment')), 'Opinión de prueba');
  }

  Future<void> tap(WidgetTester t, String label) async {
    await t.ensureVisible(find.text(label));
    await t.pumpAndSettle();
    await t.tap(find.text(label));
    await t.pumpAndSettle();
  }

  testWidgets('reseñas conserva el título y los controles a 320 px y 200 %',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 800);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await screen(t, ReviewRepository());

    final title = find.text('Reseñas');
    expect(title.hitTestable(), findsOneWidget);
    expect(find.text('Actualizar reseñas').hitTestable(), findsOneWidget);
    final list = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;
    final send = find.text('Enviar reseña');
    await t.scrollUntilVisible(send, 150, scrollable: list);
    await t.pumpAndSettle();
    expect(send.hitTestable(), findsOneWidget);

    await t.scrollUntilVisible(find.text('Siguiente'), 150, scrollable: list);
    await t.pumpAndSettle();
    expect(find.text('Anterior'), findsOneWidget);
    expect(find.text('Página 1'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'K respuesta perdida conserva estrellas y texto; reintenta la misma reseña',
      (t) async {
    final repo = ReviewRepository()
      ..postFailure = const ApiException(
          statusCode: 503, code: 'OFFLINE', message: 'Sin respuesta');
    await screen(t, repo);
    expect(find.text('Sin reseñas'), findsOneWidget);
    await fill(t);
    await tap(t, 'Enviar reseña');
    expect(
        t
            .widget<TextField>(find.byKey(const Key('review-comment')))
            .controller!
            .text,
        'Opinión de prueba');
    expect(
        t.widget<TextField>(find.byKey(const Key('review-comment'))).readOnly,
        isTrue);
    repo.postFailure = null;
    await tap(t, 'Reintentar la misma reseña');
    expect(repo.posts, hasLength(2));
    expect(repo.posts[0], repo.posts[1]);
    expect(repo.rows, hasLength(1));
    expect(find.text('4.00 de 5 · 1 reseña'), findsOneWidget);
    expect(find.text('Ya registraste una reseña para esta cuidadora.'),
        findsOneWidget);
    expect(find.byKey(const Key('review-comment')), findsNothing);
  });
  testWidgets(
      'K recibo guardado impide otra reseña aunque falle la actualización',
      (t) async {
    final repo = ReviewRepository()..failRefreshAfterSave = true;
    await screen(t, repo);
    await fill(t);
    await tap(t, 'Enviar reseña');
    expect(find.text('Ya registraste una reseña para esta cuidadora.'),
        findsOneWidget);
    expect(find.byKey(const Key('review-comment')), findsNothing);
    expect(find.text('Sin reseñas'), findsNothing);
    expect(find.text('No hay reseñas visibles en esta página.'), findsNothing);
    repo.readFailure = null;
    await tap(t, 'Actualizar reseñas');
    expect(find.text('4.00 de 5 · 1 reseña'), findsOneWidget);
    expect(repo.posts, hasLength(1));
  });
  testWidgets(
      'K sin elegibilidad y cuidadora no muestran formulario ni borrado',
      (t) async {
    final repo = ReviewRepository()..eligible = false;
    await screen(t, repo);
    expect(find.byKey(const Key('review-comment')), findsNothing);
    expect(find.textContaining('Para reseñar necesitas contacto previo'),
        findsOneWidget);
    repo.eligible = true;
    repo.rows.add(repo.record());
    await screen(t, repo, role: RoleType.caregiver);
    expect(find.byKey(const Key('review-comment')), findsNothing);
    expect(find.text('Enviar reseña'), findsNothing);
    expect(find.textContaining('Borrar'), findsNothing);
    expect(repo.posts, isEmpty);
  });
  testWidgets('K médico y adulto mayor no consultan la vitrina de reseñas',
      (t) async {
    for (final role in [RoleType.doctor, RoleType.elder]) {
      final repo = ReviewRepository();
      await screen(t, repo, role: role);
      expect(repo.reads, isEmpty);
      expect(find.byKey(const Key('review-comment')), findsNothing);
    }
  });
  testWidgets(
      'K un error transitorio conserva filas y revocación confirmada las oculta',
      (t) async {
    final repo = ReviewRepository()..eligible = false;
    repo.rows.add(repo.record());
    await screen(t, repo);
    repo.readFailure = const ApiException(
        statusCode: 503, code: 'OFFLINE', message: 'Error de red');
    await tap(t, 'Actualizar reseñas');
    expect(find.text('Opinión de prueba'), findsOneWidget);
    repo.readFailure = const ApiException(
        statusCode: 403, code: 'DENIED', message: 'Permiso retirado');
    await tap(t, 'Actualizar reseñas');
    expect(find.text('Opinión de prueba'), findsNothing);
    expect(find.text('Permiso retirado'), findsOneWidget);
  });
  testWidgets('K reporte usa ReportAction con el identificador y tipo review',
      (t) async {
    final repo = ReviewRepository()..eligible = false;
    repo.rows.add(repo.record());
    Map<String, dynamic>? report;
    await screen(t, repo, api: (r) {
      report = Map<String, dynamic>.from(r.data as Map);
      return {'id': 'report'};
    });
    await tap(t, 'Reportar');
    final reason = find.byType(TextField).last;
    await t.enterText(reason, 'Revisar este comentario');
    await tap(t, 'Enviar reporte');
    expect(report?['content_type'], 'review');
    expect(report?['content_ref'], ReviewRepository.review);
  });
  testWidgets('K Atrás confirma descarte y cancelar mantiene el borrador',
      (t) async {
    final repo = ReviewRepository();
    final router = GoRouter(routes: [
      GoRoute(
          path: '/',
          builder: (_, __) => const Scaffold(body: Text('Origen QA'))),
      GoRoute(
          path: '/reviews',
          builder: (_, __) =>
              const CaregiverReviewsScreen(caregiverId: ReviewRepository.cg))
    ]);
    addTearDown(router.dispose);
    await screen(t, repo, child: MaterialApp.router(routerConfig: router));
    router.push('/reviews');
    await t.pumpAndSettle();
    await fill(t);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Hay una reseña sin confirmar'), findsOneWidget);
    await t.tap(find.text('Seguir aquí'));
    await t.pumpAndSettle();
    expect(
        t
            .widget<TextField>(find.byKey(const Key('review-comment')))
            .controller!
            .text,
        'Opinión de prueba');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tap(find.text('Salir y descartar borrador'));
    await t.pumpAndSettle();
    expect(find.text('Origen QA'), findsOneWidget);
    expect(repo.posts, isEmpty);
  });
  testWidgets('K vitrina muestra promedio y se actualiza al volver de reseñas',
      (t) async {
    final repo = ReviewRepository();
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const MarketScreen()),
      GoRoute(
          path: '/marketplace/caregivers/:id/reviews',
          builder: (_, s) =>
              CaregiverReviewsScreen(caregiverId: s.pathParameters['id']!))
    ]);
    addTearDown(router.dispose);
    await screen(t, repo, child: MaterialApp.router(routerConfig: router));
    expect(find.textContaining('Sin reseñas'), findsOneWidget);
    final profileButton = find.descendant(
        of: find.byKey(const Key('listing-${ReviewRepository.cg}')),
        matching: find.widgetWithText(OutlinedButton, 'Ver perfil'));
    await t.scrollUntilVisible(profileButton, 160,
        scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(t.element(profileButton), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(profileButton.hitTestable());
    await t.pumpAndSettle();
    await tap(t, 'Ver reseñas');
    await fill(t);
    await tap(t, 'Enviar reseña');
    await t.tap(find.byTooltip('Volver a la vitrina'));
    await t.pumpAndSettle();
    expect(find.text('4.00 de 5 · 1 reseña'), findsOneWidget);
    // Finish the existing usage batching timer in this integration harness.
    await t.pump(const Duration(seconds: 11));
    await t.pumpAndSettle();
  });
}
