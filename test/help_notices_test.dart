import 'package:flutter_test/flutter_test.dart';
import '../integration_test/support/help_notices.dart';

void main() {
  test('el resumen automático no se cuenta como un control de ayuda', () {
    final help = {
      'channel': 'agecare_incoming_help_v1',
      'summary': false,
      'title': 'Prueba de ayuda',
      'actions': ['Silenciar'],
    };
    final summary = {
      'channel': 'agecare_incoming_help_v1',
      'summary': true,
      'title': null,
      'actions': <String>[],
    };
    expect(helpNotices([help, summary]), [help]);
  });

  test('un aviso individual sin botones permanece visible para la verificación',
      () {
    final missingControls = {'summary': false, 'actions': <String>[]};
    expect(helpNotices([missingControls]), [missingControls]);
    expect(helpNotices([]), isEmpty);
  });
}
