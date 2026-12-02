import 'package:agecare_app/features/controls/data/clinical_file_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:open_filex/open_filex.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
      'selector real, apertura privada y limpieza sin permisos de almacenamiento',
      (t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: Center(
                child: Text(
                    'Selecciona agecare-d2-qa.pdf en el selector Android')))));
    final cache = ClinicalFileCache();
    addTearDown(cache.clear);
    await cache.bindOwner('qa-native-files');
    final lease = cache.lease('qa-native-files', 'qa-circle');
    // Select a synthetic fixture through Android DocumentsUI; no channel mocks.
    final selected = await cache.pick(lease);
    expect(selected, isNotNull,
        reason: 'Elige agecare-d2-qa.pdf en el selector del sistema.');
    expect(selected!.name, 'agecare-d2-qa.pdf');
    expect(selected.bytes.length, lessThanOrEqualTo(maxClinicalFile));
    final result = await cache.open(
        lease, 'qa-native-file', 'application/pdf', selected.bytes);
    expect(result.type, anyOf(ResultType.done, ResultType.noAppToOpen),
        reason: result.message);
    expect(await cache.leaveCircle('qa-circle'), isTrue);
    await expectLater(
        cache.open(lease, 'old', 'application/pdf', selected.bytes),
        throwsStateError);
    expect(await cache.clear(), isTrue);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
