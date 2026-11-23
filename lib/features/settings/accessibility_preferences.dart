import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class PreferenceStore {
  Future<String?> read();
  Future<void> write(String value);
}

class DevicePreferenceStore implements PreferenceStore {
  final _storage = const FlutterSecureStorage();
  @override
  Future<String?> read() => _storage.read(key: 'agecare_accessibility_v1');
  @override
  Future<void> write(String value) =>
      _storage.write(key: 'agecare_accessibility_v1', value: value);
}

enum AgeCareAccent {
  brand('AgeCare'),
  teal('Verde'),
  plum('Ciruela');

  const AgeCareAccent(this.label);
  final String label;
}

class AccessibilityPreferences {
  final double scale;
  final bool highContrast;
  final bool darkMode;
  final AgeCareAccent accent;
  final String? error;
  const AccessibilityPreferences(
      {this.scale = 1,
      this.highContrast = false,
      this.darkMode = false,
      this.accent = AgeCareAccent.brand,
      this.error});
}

class AccessibilityController extends StateNotifier<AccessibilityPreferences> {
  final PreferenceStore store;
  int _revision = 0;
  Future<void> _writes = Future.value();
  AccessibilityController(this.store)
      : super(const AccessibilityPreferences()) {
    _restore();
  }
  Future<void> _restore() async {
    final revision = _revision;
    try {
      final value = await store.read();
      if (!mounted || revision != _revision || value == null) return;
      final data = jsonDecode(value) as Map;
      final scale = (data['scale'] as num).toDouble();
      if (![1.0, 1.25, 1.5, 2.0].contains(scale) || data['contrast'] is! bool) {
        return;
      }
      state = AccessibilityPreferences(
          scale: scale,
          highContrast: data['contrast'] as bool,
          darkMode: data['dark'] == true,
          accent: AgeCareAccent.values
                  .where((v) => v.name == data['accent'])
                  .firstOrNull ??
              AgeCareAccent.brand);
    } catch (_) {/* Invalid preferences must not prevent access. */}
  }

  Future<void> update(
      {double? scale,
      bool? contrast,
      AgeCareAccent? accent,
      bool? darkMode}) async {
    final next = scale ?? state.scale;
    if (![1.0, 1.25, 1.5, 2.0].contains(next)) return;
    final revision = ++_revision;
    final value = AccessibilityPreferences(
        scale: next,
        highContrast: contrast ?? state.highContrast,
        darkMode: darkMode ?? state.darkMode,
        accent: accent ?? state.accent);
    state = value;
    final write = _writes.then((_) => store.write(jsonEncode({
          'scale': value.scale,
          'contrast': value.highContrast,
          'dark': value.darkMode,
          'accent': value.accent.name
        })));
    _writes = write.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    try {
      await write;
    } catch (_) {
      if (mounted && revision == _revision) {
        state = AccessibilityPreferences(
            scale: value.scale,
            highContrast: value.highContrast,
            darkMode: value.darkMode,
            accent: value.accent,
            error:
                'No pudimos guardar la preferencia. Puedes seguir usando la app y volver a intentarlo.');
      }
    }
  }
}

final accessibilityProvider =
    StateNotifierProvider<AccessibilityController, AccessibilityPreferences>(
        (ref) => AccessibilityController(DevicePreferenceStore()));
