import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/photos/photo_heart.dart';

void main() {
  testWidgets('L3 error conserva objetivo y reintento no invierte corazón',
      (t) async {
    final values = <bool>[];
    var fail = true;
    final data = <String, dynamic>{
      'photo_id': 'f',
      'can_react': true,
      'hearted_by_me': false,
      'heart_count': 0
    };
    await t.pumpWidget(ProviderScope(
        overrides: [
          photoHeartWriterProvider.overrideWithValue((p, id, a, c) async {
            values.add(a);
            if (fail) throw StateError('offline');
          })
        ],
        child: MaterialApp(
            home: Scaffold(
                body: PhotoHeart(
                    patient: 'p', photo: data, refresh: () async {})))));
    await t.tap(find.text('Me gusta'));
    await t.pumpAndSettle();
    expect(find.textContaining('No pudimos confirmar'), findsOneWidget);
    fail = false;
    await t.tap(find.text('Reintentar corazón'));
    await t.pumpAndSettle();
    expect(values, [true, true]);
  });
  testWidgets('L3 familia ve conteo sin acción', (t) async {
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(
            home: Scaffold(
                body: PhotoHeart(
                    patient: 'p',
                    photo: const {'heart_count': 2},
                    refresh: () async {})))));
    expect(find.text('2 corazones'), findsOneWidget);
    expect(find.text('Me gusta'), findsNothing);
  });
}
