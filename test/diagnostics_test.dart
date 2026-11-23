import 'package:flutter_test/flutter_test.dart';
import 'package:agecare_app/core/diagnostics/app_diagnostics.dart';

void main() {
  test('registro rechaza contenido arbitrario y limita retención en memoria',
      () {
    AppDiagnostics.clear();
    AppDiagnostics.record(DiagnosticKind.apiError,
        requestId: 'secret-password-clinical-text', status: 401);
    expect(AppDiagnostics.events.single.keys.toSet(), {'at', 'kind', 'status'});
    for (int i = 0; i < 80; i++) {
      AppDiagnostics.record(DiagnosticKind.frameworkError);
    }
    expect(AppDiagnostics.events.length, 60);
    expect(() => AppDiagnostics.events.last['payload'] = 'x',
        throwsUnsupportedError);
    AppDiagnostics.clear();
    expect(AppDiagnostics.events, isEmpty);
  });
}
