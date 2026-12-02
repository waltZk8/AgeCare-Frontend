import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/chat/presentation/dictation_control.dart';

class Recognizer implements DictationPort {
  void Function(String)? text;
  VoidCallback? done, error;
  bool unavailable = false;
  int cancels = 0;
  Completer<void>? wait;
  @override
  Future<void> start(
      void Function(String) t, VoidCallback d, VoidCallback e) async {
    if (unavailable) throw StateError('permission');
    text = t;
    done = d;
    error = e;
    if (wait != null) {
      await wait!.future;
    }
  }

  @override
  Future<void> cancel() async {
    cancels++;
  }
}

Future<void> mount(
    WidgetTester t, Recognizer r, TextEditingController draft) async {
  await t.pumpWidget(
    ProviderScope(
      overrides: [dictationFactoryProvider.overrideWithValue(() => r)],
      child: MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
        child: Column(children: [
          TextField(controller: draft),
          DictationControl(draft: draft, enabled: true, onActive: (_) {})
        ]),
      ))),
    ),
  );
}

void main() {
  test('L5 sin motor local el adaptador no solicita captura', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel = MethodChannel('cl.agecare.app/local_speech');
    final methods = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return false;
    });
    try {
      await expectLater(
          DeviceDictation().start((_) {}, () {}, () {}), throwsStateError);
      expect(methods, ['available']);
    } finally {
      debugDefaultTargetPlatformOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    }
  });
  WidgetController.hitTestWarningShouldBeFatal = true;
  testWidgets('L5 cerrar durante preparación ignora inicio tardío', (t) async {
    final r = Recognizer()..wait = Completer<void>();
    final draft = TextEditingController();
    addTearDown(draft.dispose);
    await mount(t, r, draft);
    await t.tap(find.text('Dictar mensaje'));
    await t.pump();
    await t.pumpWidget(const SizedBox.shrink());
    r.wait!.complete();
    r.text!('Texto tardío');
    await t.pumpAndSettle();
    expect(draft.text, isEmpty);
    expect(t.takeException(), isNull);
  });
  testWidgets('L5 segundo plano detiene y descarta callbacks tardíos',
      (t) async {
    final r = Recognizer(), draft = TextEditingController();
    addTearDown(draft.dispose);
    await mount(t, r, draft);
    await t.tap(find.text('Dictar mensaje'));
    await t.pumpAndSettle();
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await t.pumpAndSettle();
    r.text!('Tardío');
    await t.pump();
    expect(draft.text, isEmpty);
    expect(r.cancels, greaterThan(0));
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
      'L5 parcial no envía ni sobrescribe; agregar conserva edición manual',
      (t) async {
    final r = Recognizer(), draft = TextEditingController(text: 'Hola');
    addTearDown(draft.dispose);
    await mount(t, r, draft);
    await t.tap(find.text('Dictar mensaje'));
    await t.pumpAndSettle();
    r.text!('mi familia');
    await t.pumpAndSettle();
    expect(draft.text, 'Hola');
    draft.text = 'Editado';
    r.done!();
    await t.pumpAndSettle();
    await t.tap(find.text('Agregar dictado al mensaje'));
    await t.pumpAndSettle();
    expect(draft.text, 'Editado mi familia');
    r.text!('tardío');
    await t.pumpAndSettle();
    expect(draft.text, 'Editado mi familia');
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('L5 permiso denegado o motor ausente conserva borrador',
      (t) async {
    final r = Recognizer()..unavailable = true;
    final draft = TextEditingController(text: 'Guardado');
    addTearDown(draft.dispose);
    await mount(t, r, draft);
    await t.tap(find.text('Dictar mensaje'));
    await t.pumpAndSettle();
    expect(find.textContaining('Dictado local no disponible'), findsOneWidget);
    expect(draft.text, 'Guardado');
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('L5 error conserva parcial; cerrar ignora resultado tardío',
      (t) async {
    final r = Recognizer(), draft = TextEditingController();
    addTearDown(draft.dispose);
    await mount(t, r, draft);
    await t.tap(find.text('Dictar mensaje'));
    await t.pumpAndSettle();
    r.text!('Parcial');
    r.error!();
    await t.pumpAndSettle();
    expect(find.text('Parcial'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    r.text!('Tarde');
    await t.pump();
    expect(draft.text, isEmpty);
    expect(r.cancels, greaterThan(0));
  });
}
