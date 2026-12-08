import 'dart:async';

import 'package:agecare_app/features/chat/presentation/dictation_control.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Recognizer implements DictationPort {
  void Function(String)? text;
  VoidCallback? done, error;
  int starts = 0, cancels = 0;
  Completer<void>? wait;
  @override
  Future<void> start(
      void Function(String) t, VoidCallback d, VoidCallback e) async {
    starts++;
    text = t;
    done = d;
    error = e;
    if (wait != null) await wait!.future;
  }

  @override
  Future<void> cancel() async => cancels++;
}

class _Harness {
  final recognizer = _Recognizer();
  final draft = TextEditingController();
  final enabled = ValueNotifier<bool>(true);
  final active = <bool>[];
  final pending = <bool>[];

  Future<void> mount(WidgetTester t, {int limit = 2000}) async {
    addTearDown(draft.dispose);
    addTearDown(enabled.dispose);
    await t.pumpWidget(ProviderScope(
      overrides: [
        dictationFactoryProvider.overrideWithValue(() => recognizer),
      ],
      child: MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: ValueListenableBuilder<bool>(
        valueListenable: enabled,
        builder: (_, on, __) => DictationControl(
            draft: draft,
            enabled: on,
            limit: limit,
            onActive: active.add,
            onPending: pending.add),
      )))),
    ));
  }

  Future<void> start(WidgetTester t) async {
    await t.tap(find.text('Dictar mensaje'));
    await t.pump();
    await t.pump();
  }

  Future<void> unmount(WidgetTester t) async {
    await t.pumpWidget(const SizedBox.shrink());
  }
}

final _mainButton =
    find.byWidgetPredicate((w) => w is ButtonStyleButton && w is! TextButton);

/// Simula el motor nativo: entrega un evento desde la plataforma hacia Dart.
Future<void> _nativeEvent(Map<String, Object?> data) async {
  const codec = StandardMethodCodec();
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage('cl.agecare.app/local_speech',
          codec.encodeMethodCall(MethodCall('event', data)), (ByteData? _) {});
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeviceDictation con motor local simulado', () {
    const local = MethodChannel('cl.agecare.app/local_speech');
    const speech = MethodChannel('plugin.csdcorp.com/speech_to_text');
    final calls = <MethodCall>[];
    var localAvailable = true;
    var speechReady = true;
    var locales = <String>[
      'en_US:English',
      'es_ES:Español',
      'es_CL:Español Chile'
    ];

    setUp(() {
      calls.clear();
      localAvailable = true;
      speechReady = true;
      locales = ['en_US:English', 'es_ES:Español', 'es_CL:Español Chile'];
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(local, (call) async {
        calls.add(call);
        return call.method == 'available' ? localAvailable : null;
      });
      messenger.setMockMethodCallHandler(speech, (call) async {
        if (call.method == 'initialize') return speechReady;
        if (call.method == 'locales') return locales;
        return null;
      });
    });
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(local, null);
      messenger.setMockMethodCallHandler(speech, null);
    });

    // Esta prueba va primero: SpeechToText recuerda una inicialización exitosa.
    test('si el reconocedor no se inicializa falla sin pedir captura',
        () async {
      speechReady = false;
      final port = DeviceDictation();
      await expectLater(port.start((_) {}, () {}, () {}), throwsStateError);
      expect(calls.map((c) => c.method), ['available']);
    });

    test('en una plataforma que no es Android no consulta al motor', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await expectLater(
          DeviceDictation().start((_) {}, () {}, () {}), throwsStateError);
      expect(calls, isEmpty);
    });

    test('sin modelo en español falla y no inicia captura', () async {
      locales = ['en_US:English', 'fr_FR:Français'];
      await expectLater(
          DeviceDictation().start((_) {}, () {}, () {}), throwsStateError);
      expect(calls.map((c) => c.method), ['available']);
    });

    test('prefiere es_CL, entrega texto y avisa fin; ignora ids ajenos',
        () async {
      final port = DeviceDictation();
      final texts = <String>[];
      var done = 0, errors = 0;
      await port.start(texts.add, () => done++, () => errors++);
      final start = calls.lastWhere((c) => c.method == 'start');
      final id = (start.arguments as Map)['id'] as String;
      expect((start.arguments as Map)['locale'], 'es_CL');
      expect(id, isNotEmpty);

      await _nativeEvent({'id': 'otro-id', 'text': 'ajeno'});
      expect(texts, isEmpty);
      await _nativeEvent({'id': id, 'text': 'hola abuela'});
      expect(texts, ['hola abuela']);
      await _nativeEvent({'id': id, 'text': 'hola abuela', 'done': true});
      expect(texts, hasLength(2));
      expect(done, 1);
      expect(errors, 0);
      await _nativeEvent({'id': id, 'error': true});
      expect(errors, 1);
      await _nativeEvent({'id': id});
      expect(texts, hasLength(2));
      await port.cancel();
    });

    test('sin es_CL elige el primer idioma español de la lista del motor',
        () async {
      locales = ['en_US:English', 'es_ES:Español', 'es_MX:Castellano México'];
      final port = DeviceDictation();
      await port.start((_) {}, () {}, () {});
      final start = calls.lastWhere((c) => c.method == 'start');
      expect((start.arguments as Map)['locale'], 'es_MX');
      await port.cancel();
    });

    test('cancelar avisa al motor una vez y descarta eventos tardíos',
        () async {
      final port = DeviceDictation();
      final texts = <String>[];
      await port.start(texts.add, () {}, () {});
      final id = (calls.lastWhere((c) => c.method == 'start').arguments
          as Map)['id'] as String;
      await port.cancel();
      final cancel = calls.where((c) => c.method == 'cancel').toList();
      expect(cancel, hasLength(1));
      expect((cancel.single.arguments as Map)['id'], id);
      await _nativeEvent({'id': id, 'text': 'tardío'});
      expect(texts, isEmpty);
      await port.cancel();
      expect(calls.where((c) => c.method == 'cancel'), hasLength(1));
    });

    test('un nuevo inicio invalida al anterior', () async {
      final port = DeviceDictation();
      final first = <String>[], second = <String>[];
      await port.start(first.add, () {}, () {});
      final firstId = (calls.lastWhere((c) => c.method == 'start').arguments
          as Map)['id'] as String;
      await port.start(second.add, () {}, () {});
      final secondId = (calls.lastWhere((c) => c.method == 'start').arguments
          as Map)['id'] as String;
      expect(secondId, isNot(firstId));
      await _nativeEvent({'id': firstId, 'text': 'viejo'});
      await _nativeEvent({'id': secondId, 'text': 'nuevo'});
      expect(first, isEmpty);
      expect(second, ['nuevo']);
      await port.cancel();
    });

    test('si el motor local no está disponible no inicia la captura', () async {
      localAvailable = false;
      await expectLater(
          DeviceDictation().start((_) {}, () {}, () {}), throwsStateError);
      expect(calls.map((c) => c.method), ['available']);
    });
  });

  group('DictationControl', () {
    testWidgets('mientras prepara ofrece cancelar y vuelve al estado inicial',
        (t) async {
      final h = _Harness();
      h.recognizer.wait = Completer<void>();
      await h.mount(t);
      await h.start(t);
      expect(find.text('Cancelar preparación del dictado'), findsOneWidget);
      expect(h.active, [true]);
      expect(h.pending.last, isTrue);
      await t.tap(find.text('Cancelar preparación del dictado'));
      await t.pump();
      await t.pump();
      expect(h.recognizer.cancels, 1);
      expect(find.text('Dictar mensaje'), findsOneWidget);
      expect(h.active, [true, false]);
      expect(h.pending.last, isFalse);
      h.recognizer.wait!.complete();
      await t.pump();
      await h.unmount(t);
    });

    testWidgets('si el motor no responde en 8 s avisa y deja escribir',
        (t) async {
      final h = _Harness();
      h.recognizer.wait = Completer<void>();
      h.draft.text = 'Borrador intacto';
      await h.mount(t);
      await h.start(t);
      await t.pump(const Duration(seconds: 7));
      expect(find.textContaining('Dictado local no disponible'), findsNothing);
      await t.pump(const Duration(seconds: 2));
      await t.pump();
      expect(
          find.textContaining('Dictado local no disponible'), findsOneWidget);
      expect(find.text('Dictar mensaje'), findsOneWidget);
      expect(h.draft.text, 'Borrador intacto');
      expect(h.recognizer.cancels, 1);
      await h.unmount(t);
    });

    testWidgets(
        'durante la escucha detener cancela y conserva el texto parcial',
        (t) async {
      final h = _Harness();
      await h.mount(t);
      await h.start(t);
      expect(find.text('Detener dictado'), findsOneWidget);
      h.recognizer.text!('quiero agua');
      await t.pump();
      expect(find.text('quiero agua'), findsOneWidget);
      expect(
          find.text(
              'Texto reconocido: revísalo antes de agregarlo al mensaje.'),
          findsOneWidget);
      // Escuchando no se puede agregar ni descartar.
      final add = t.widget<TextButton>(
          find.widgetWithText(TextButton, 'Agregar dictado al mensaje'));
      final discard = t.widget<TextButton>(
          find.widgetWithText(TextButton, 'Descartar dictado'));
      expect(add.onPressed, isNull);
      expect(discard.onPressed, isNull);
      await t.tap(find.text('Detener dictado'));
      await t.pump();
      await t.pump();
      expect(h.recognizer.cancels, 1);
      expect(find.text('Dictar mensaje'), findsOneWidget);
      expect(find.text('quiero agua'), findsOneWidget);
      expect(h.draft.text, isEmpty);
      await h.unmount(t);
    });

    testWidgets(
        'descartar el dictado borra el texto reconocido sin tocar el borrador',
        (t) async {
      final h = _Harness();
      h.draft.text = 'Hola';
      await h.mount(t);
      await h.start(t);
      h.recognizer.text!('texto para descartar');
      await t.pump();
      h.recognizer.done!();
      await t.pump();
      expect(h.pending.last, isTrue);
      await t.tap(find.text('Descartar dictado'));
      await t.pump();
      expect(find.text('texto para descartar'), findsNothing);
      expect(find.text('Agregar dictado al mensaje'), findsNothing);
      expect(h.draft.text, 'Hola');
      expect(h.pending.last, isFalse);
      await h.unmount(t);
    });

    testWidgets(
        'agregar a un borrador vacío copia el dictado y limpia la vista',
        (t) async {
      final h = _Harness();
      await h.mount(t);
      await h.start(t);
      h.recognizer.text!('buenos días');
      h.recognizer.done!();
      await t.pump();
      await t.tap(find.text('Agregar dictado al mensaje'));
      await t.pump();
      expect(h.draft.text, 'buenos días');
      expect(h.draft.selection.baseOffset, 'buenos días'.length);
      expect(find.text('Agregar dictado al mensaje'), findsNothing);
      expect(h.recognizer.cancels, greaterThan(0));
      await h.unmount(t);
    });

    testWidgets('al superar el límite conserva el dictado y avisa', (t) async {
      final h = _Harness();
      h.draft.text = 'Hola abuela';
      await h.mount(t, limit: 20);
      await h.start(t);
      h.recognizer.text!('te llamo mañana temprano');
      h.recognizer.done!();
      await t.pump();
      await t.tap(find.text('Agregar dictado al mensaje'));
      await t.pump();
      expect(
          find.text(
              'El dictado supera el límite del mensaje. Conservamos el texto para que lo revises.'),
          findsOneWidget);
      expect(h.draft.text, 'Hola abuela');
      expect(find.text('te llamo mañana temprano'), findsOneWidget);
      await h.unmount(t);
    });

    testWidgets('justo en el límite sí se agrega', (t) async {
      final h = _Harness();
      h.draft.text = 'Hola';
      await h.mount(t, limit: 10);
      await h.start(t);
      h.recognizer.text!('  amigo ');
      h.recognizer.done!();
      await t.pump();
      await t.tap(find.text('Agregar dictado al mensaje'));
      await t.pump();
      expect(h.draft.text, 'Hola amigo');
      await h.unmount(t);
    });

    testWidgets('deshabilitar el control durante la escucha la detiene',
        (t) async {
      final h = _Harness();
      await h.mount(t);
      await h.start(t);
      expect(find.text('Detener dictado'), findsOneWidget);
      h.enabled.value = false;
      await t.pump();
      await t.pump();
      expect(h.recognizer.cancels, 1);
      expect(h.active, [true, false]);
      final button = t.widget<ButtonStyleButton>(_mainButton);
      expect(button.onPressed, isNull);
      // Un resultado tardío con el control deshabilitado se ignora.
      h.recognizer.text!('tarde');
      await t.pump();
      expect(find.text('tarde'), findsNothing);
      await h.unmount(t);
    });

    testWidgets('el fin del reconocimiento deja listo el texto para revisar',
        (t) async {
      final h = _Harness();
      await h.mount(t);
      await h.start(t);
      h.recognizer.text!('hasta pronto');
      h.recognizer.done!();
      await t.pump();
      expect(find.text('Dictar mensaje'), findsOneWidget);
      expect(find.text('hasta pronto'), findsOneWidget);
      expect(h.active, [true, false]);
      await h.unmount(t);
    });

    testWidgets('un error del motor muestra aviso y conserva lo reconocido',
        (t) async {
      final h = _Harness();
      await h.mount(t);
      await h.start(t);
      h.recognizer.text!('parcial');
      h.recognizer.error!();
      await t.pump();
      await t.pump();
      expect(find.textContaining('El dictado local no pudo continuar'),
          findsOneWidget);
      expect(find.text('parcial'), findsOneWidget);
      expect(find.text('Dictar mensaje'), findsOneWidget);
      // Reintentar limpia el aviso anterior y el parcial.
      await h.start(t);
      expect(find.textContaining('El dictado local no pudo continuar'),
          findsNothing);
      expect(find.text('parcial'), findsNothing);
      expect(h.recognizer.starts, 2);
      await h.unmount(t);
    });

    testWidgets('al pasar a segundo plano detiene el dictado activo',
        (t) async {
      final h = _Harness();
      await h.mount(t);
      await h.start(t);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(h.recognizer.cancels, 1);
      expect(h.active, [true, false]);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(find.text('Dictar mensaje'), findsOneWidget);
      // Volver a primer plano sin dictado activo no inicia nada por su cuenta.
      expect(h.recognizer.starts, 1);
      await h.unmount(t);
    });

    testWidgets('con el control deshabilitado no se puede iniciar', (t) async {
      final h = _Harness();
      h.enabled.value = false;
      await h.mount(t);
      final button = t.widget<ButtonStyleButton>(_mainButton);
      expect(button.onPressed, isNull);
      expect(h.recognizer.starts, 0);
      await h.unmount(t);
    });
  });
}
