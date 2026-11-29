import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('la app usa una sola definición de almacenamiento seguro', () {
    const shared = 'lib/core/storage/device_storage.dart';
    final sources = {
      for (final file in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart')))
        file.path.replaceAll('\\', '/'): file.readAsStringSync(),
    };
    expect(
        sources.entries
            .where((entry) => entry.value.contains('flutter_secure_storage/'))
            .map((entry) => entry.key),
        [shared]);
    final constructor = RegExp(r'\bFlutterSecureStorage\s*(?:\(|\.\s*new\b)');
    expect([
      for (final entry in sources.entries)
        ...constructor.allMatches(entry.value).map((_) => entry.key)
    ], [
      shared
    ]);
    final source = sources[shared]!;
    expect(source, contains('encryptedSharedPreferences: true'));
    expect(source, contains("sharedPreferencesName: 'agecare_photo_picker'"));
    expect(source, isNot(contains('resetOnError: true')));
  });
}
