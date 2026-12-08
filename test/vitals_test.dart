import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/vitals/vitals_panel.dart';

class VitalsFake implements VitalsRepository {
  bool allowed = true;
  Object? failure;
  final batches = <String>[];
  @override
  Future<Map<String, dynamic>> load(
          String p, bool history, int page, CancelToken c) async =>
      {'items': [], 'can_simulate': allowed, 'has_more': false};
  @override
  Future<void> membership(String p, CancelToken c) async {}
  @override
  Future<void> ingest(
      String p, Map<String, dynamic> batch, CancelToken c) async {
    batches.add(jsonEncode(batch));
    if (failure != null) throw failure!;
  }
}

class ManualVitalsFake extends VitalsFake {
  @override
  Future<Map<String, dynamic>> load(
          String p, bool history, int page, CancelToken c) async =>
      {
        'items': [
          {
            'type': 'heart_rate',
            'value': 80,
            'unit': 'bpm',
            'source': 'manual',
            'measured_at': '2026-12-02T12:00:00Z'
          }
        ],
        'can_simulate': false,
        'has_more': false
      };
}

void main() {
  Future<void> mount(WidgetTester t, VitalsFake repo) async {
    await t.pumpWidget(ProviderScope(
        overrides: [vitalsRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
            home: Scaffold(
                body: VitalsPanel(
                    patientId: 'qa',
                    onAccessLost: () {},
                    onDraftChanged: (_) {})))));
    await t.pumpAndSettle();
  }

  testWidgets('simulación identificada y permisos del servidor', (t) async {
    final repo = VitalsFake()..allowed = false;
    await mount(t, repo);
    expect(find.textContaining('No hay un wearable real'), findsOneWidget);
    expect(find.byKey(const Key('vitals-simulate')), findsNothing);
    expect(repo.batches, isEmpty);
  });
  testWidgets(
      'entrada manual no se presenta como simulador ni lectura validada',
      (t) async {
    await mount(t, ManualVitalsFake());
    expect(find.text('Origen: entrada manual. Sin verificación clínica.'),
        findsOneWidget);
    expect(find.text('Origen: simulador. Sin verificación clínica.'),
        findsNothing);
    expect(find.text('Origen: reloj. Sin verificación clínica.'), findsNothing);
    expect(
        find.textContaining(
            'Entradas manuales o de reloj sin validación clínica'),
        findsOneWidget);
  });
  testWidgets('reintento conserva UUID y muestras exactas sin duplicar lote',
      (t) async {
    final repo = VitalsFake()..failure = StateError('Red interrumpida');
    await mount(t, repo);
    await t.tap(find.byKey(const Key('vitals-simulate')));
    await t.pumpAndSettle();
    expect(find.text('Reintentar el mismo lote'), findsOneWidget);
    repo.failure = null;
    await t.tap(find.byKey(const Key('vitals-simulate')));
    await t.pumpAndSettle();
    expect(repo.batches, hasLength(2));
    expect(repo.batches[0], repo.batches[1]);
    final batch = jsonDecode(repo.batches.first);
    expect(batch['source'], 'simulator');
    expect(batch['readings'], hasLength(12));
    expect(find.textContaining('No son mediciones de una persona'),
        findsOneWidget);
  });
}
