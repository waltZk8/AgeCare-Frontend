import 'package:agecare_app/core/domain/enums.dart';
import 'package:agecare_app/features/chat/presentation/chat_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import '../test/workspace_navigation_test.dart'
    show workspaceHarness, workspaceRouter;

Future<void> androidBack(WidgetTester t, Finder destination) async {
  await const MethodChannel('cl.agecare.app/navigation_qa')
      .invokeMethod<void>('back');
  final limit = DateTime.now().add(const Duration(seconds: 5));
  while (destination.evaluate().isEmpty && DateTime.now().isBefore(limit)) {
    await t.pump(const Duration(milliseconds: 100));
  }
  await t.pumpAndSettle();
  expect(destination, findsOneWidget);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  for (final role in RoleType.values) {
    testWidgets(
        'Atrás del dispatcher Android conserva secciones y origen ${role.name}',
        (t) async {
      final router = workspaceRouter();
      addTearDown(router.dispose);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(workspaceHarness(router, role));
      router.push('/patients/qa');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('circle-tab-more')).hitTestable());
      await t.pumpAndSettle();
      await androidBack(t, find.byType(ChatPanel));
      expect(find.byType(ChatPanel), findsOneWidget);
      await androidBack(t, find.text('Origen QA'));
      expect(find.text('Origen QA'), findsOneWidget);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
  for (final role in RoleType.values) {
    testWidgets('entrada directa conserva manejo Android de Atrás ${role.name}',
        (t) async {
      final router = workspaceRouter();
      addTearDown(router.dispose);
      router.go('/patients/qa');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(workspaceHarness(router, role));
      await t.pumpAndSettle();
      await androidBack(t, find.text('Círculos QA'));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('Atrás Android protege la foto elegida y deja continuar',
      (t) async {
    final router = workspaceRouter();
    addTearDown(router.dispose);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpWidget(workspaceHarness(router, RoleType.family));
    router.push('/patients/qa');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('communication-photos')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('photos-pick')));
    await t.pumpAndSettle();
    await androidBack(t, find.byType(AlertDialog));
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.tap(find.text('Seguir aquí'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('photos-share')), findsOneWidget);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
