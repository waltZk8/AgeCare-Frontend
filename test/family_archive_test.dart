import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/core/network/api_client.dart';
import 'package:agecare_app/core/providers/core_providers.dart';
import 'package:agecare_app/features/auth/presentation/providers/session_provider.dart';
import 'package:agecare_app/features/patients/presentation/screens/circle_overview.dart';
import 'package:agecare_app/features/patients/presentation/screens/patient_detail_screen.dart';
import 'package:agecare_app/features/shell/presentation/screens/dashboard_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'workspace_navigation_test.dart' show NavigationSession;

void main() {
  for (final owner in [true, false]) {
    testWidgets('solo el responsable retira la ficha activa: $owner',
        (t) async {
      final requests = <RequestOptions>[];
      final patient = {
        'patient_id': 'qa',
        'full_name': 'Persona de prueba',
        'role': 'family',
        'is_owner': owner,
        'version': 7,
      };
      final dio = Dio()
        ..interceptors.add(InterceptorsWrapper(onRequest: (r, h) {
          requests.add(r);
          final data = switch (r.path) {
            '/patients' => {
                'items': [patient]
              },
            '/patients/qa' => patient,
            '/patients/qa/archive' => {'archived': true},
            _ => <String, dynamic>{},
          };
          h.resolve(Response(requestOptions: r, data: data, statusCode: 200));
        }));
      final api = ApiClient(dioClient: dio);
      addTearDown(api.dispose);
      final router = GoRouter(initialLocation: '/shell', routes: [
        GoRoute(
            path: '/shell',
            builder: (_, __) => const DashboardScreen(showCircleList: true)),
        GoRoute(
            path: '/patients/qa',
            builder: (_, __) => const PatientDetailScreen(patientId: 'qa')),
      ]);
      addTearDown(router.dispose);
      await t.pumpWidget(ProviderScope(overrides: [
        sessionProvider.overrideWith(() => NavigationSession(RoleType.family)),
        apiClientProvider.overrideWithValue(api),
        circleOverviewProvider('qa').overrideWith((_) async => {}),
      ], child: MaterialApp.router(routerConfig: router)));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('create-patient')), findsNothing);
      router.push('/patients/qa');
      await t.pumpAndSettle();
      final archive = find.byKey(const Key('archive-patient'));
      if (!owner) {
        expect(archive, findsNothing);
        expect(requests.where((r) => r.method == 'POST'), isEmpty);
        return;
      }
      await t.scrollUntilVisible(archive, 120,
          scrollable: find.byType(Scrollable).first);
      await t.pumpAndSettle();
      await t.tap(archive.hitTestable());
      await t.pumpAndSettle();
      expect(find.textContaining('dejará de verse para todo el círculo'),
          findsOneWidget);
      expect(requests.where((r) => r.method == 'POST'), isEmpty);
      final confirm = find.widgetWithText(FilledButton, 'Eliminar ficha');
      await t.tap(confirm.hitTestable());
      await t.pumpAndSettle();
      final post = requests.singleWhere((r) => r.method == 'POST');
      expect(post.path, '/patients/qa/archive');
      expect(post.data, {'version': 7});
      expect(router.routeInformationProvider.value.uri.path, '/shell');
      expect(find.byKey(const Key('patient-qa')), findsNothing);
      expect(find.byKey(const Key('create-patient')), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
