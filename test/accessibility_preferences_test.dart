import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/features/settings/accessibility_preferences.dart';

class StoreFake implements PreferenceStore {
  Completer<String?>? delayed;
  String? value;
  int calls = 0;
  bool failFirst = false;
  @override
  Future<String?> read() async => delayed != null ? delayed!.future : value;
  @override
  Future<void> write(String v) async {
    if (++calls == 1 && failFirst) throw StateError('Storage unavailable');
    value = v;
  }
}

void main() {
  test('preferencia elegida no se pierde por lectura inicial tardía', () async {
    final store = StoreFake()..delayed = Completer<String?>();
    final controller = AccessibilityController(store);
    addTearDown(controller.dispose);
    await controller.update(scale: 2, contrast: true);
    store.delayed!.complete('{"scale":1,"contrast":false}');
    await Future<void>.delayed(Duration.zero);
    expect(controller.state.scale, 2);
    expect(controller.state.highContrast, true);
  });
  test('fallo de almacenamiento se informa y siguientes cambios se guardan',
      () async {
    final store = StoreFake()..failFirst = true;
    final controller = AccessibilityController(store);
    addTearDown(controller.dispose);
    await controller.update(scale: 1.5);
    expect(controller.state.error, isNotNull);
    await controller.update(contrast: true);
    expect(controller.state.error, isNull);
    expect(jsonDecode(store.value!)['scale'], 1.5);
    expect(jsonDecode(store.value!)['contrast'], true);
  });
  test('datos corruptos no impiden el acceso y no guardan datos personales',
      () async {
    final store = StoreFake()..value = 'broken';
    final controller = AccessibilityController(store);
    addTearDown(controller.dispose);
    await Future<void>.delayed(Duration.zero);
    expect(controller.state.scale, 1);
    await controller.update(scale: 1.25);
    expect(
        (jsonDecode(store.value!) as Map).keys.toSet(), {'scale', 'contrast'});
  });
}
