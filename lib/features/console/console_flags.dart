/// Soporte, términos y contenido de la consola.
///
/// Activos salvo que se compile con `--dart-define=ENABLE_CONSOLE_PILOT=false`.
const consoleScreensEnabled =
    bool.fromEnvironment('ENABLE_CONSOLE_PILOT', defaultValue: true);
