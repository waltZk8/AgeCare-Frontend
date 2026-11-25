import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/notifications/notifications_screen.dart';

void main() {
  test('avisos solo navegan a destinos internos conocidos', () {
    expect(
        noticeDestination({
          'view': 'chat',
          'patient_context': {'patient_id': '../../login'}
        }),
        isNull);
    expect(
        noticeDestination({
          'view': 'https://external.example',
          'url': 'https://external.example'
        }),
        isNull);
    expect(
        noticeDestination({
          'view': 'routine',
          'patient_context': {
            'patient_id': '00000000-0000-0000-0000-000000000001'
          }
        }),
        '/patients/00000000-0000-0000-0000-000000000001?section=agenda');
    expect(noticeDestination({'view': 'marketplace'}), '/marketplace');
  });
  testWidgets('bandeja vacía muestra el estado de avisos y su límite de uso',
      (t) async {
    await t.pumpWidget(ProviderScope(overrides: [
      noticesFeedProvider
          .overrideWith((ref) async => {'items': [], 'unread': 0})
    ], child: const MaterialApp(home: NotificationsScreen())));
    await t.pumpAndSettle();
    expect(find.text('No tienes avisos disponibles.'), findsOneWidget);
    expect(find.textContaining('no es un servicio de emergencias'),
        findsOneWidget);
    expect(find.text('El envío todavía no está disponible.'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
