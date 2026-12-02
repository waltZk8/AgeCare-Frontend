# F2 · Informe de la segunda ronda

## 1. Arquitectura, UX y valor

1. Un HTTP 401 durante una consulta conserva los recordatorios y su preferencia. Se corrigieron la conciliación general y la comprobación de membresía de Medicamentos. Los rechazos 403 y 404 siguen retirando lo que perdió acceso. El vencimiento confirmado limpia los avisos al desvincular la sesión.
2. Al desactivar los avisos o salir, la app conserva en almacenamiento seguro la marca de borrado pendiente. Reintenta al iniciar y al volver a primer plano, incluso sin sesión. Una activación explícita espera a cualquier borrado nativo en curso y solo sustituye la marca si confirma el nuevo registro. Los reintentos en cola revisan el estado persistido antes de actuar.
3. El control muestra la preferencia guardada aunque falle la consulta de agenda o la lectura del permiso de hora exacta. Si quedó activada pero sin programar, ofrece desactivarla e informa que reintentará al volver a la app.

## 2. Riesgos y alcance

Si ni el borrado del token ni la revocación llegan a confirmarse, el teléfono podría seguir recibiendo avisos nuevos mientras la sesión anterior y el token sigan vigentes. La duración de sesión predeterminada es de hasta 30 días desde su emisión. Una hora es el límite de cada aviso enviado. La [guía móvil](avisos.md) actualiza esta distinción sin editar la guía del servidor.

La validación de FCM y del ciclo de vida se hizo con puertos simulados de Flutter. La entrega real y la invalidación del token en un Android físico siguen pendientes. Se aplicaron las [reglas permanentes de calidad](../../../../contexto/REGLAS_CALIDAD_CODEX.md) dentro del alcance de esta ronda.

## 3. Verificación

- En la versión previa fallaron seis comprobaciones de regresión que cubren los tres casos. [Registro de reproducción](../../build/qa-f2-correcciones-2-red.log).
- `flutter analyze --no-pub` terminó sin incidencias en 10,4 s y con salida 0. [Registro de análisis](../../build/qa-f2-correcciones-2-analyze.log).
- `flutter test --no-pub` completo aprobó 379 pruebas en 2 min 11 s y terminó con salida 0. Incluye el reintento al abrir y volver mientras la sesión aún se está restaurando. [Registro de pruebas](../../build/qa-f2-correcciones-2-suite.log).
- El alcance de cambios y pruebas de esta ronda se limitó al frontend.

La prueba anterior de 401 trataba una pérdida de autenticación provisional como una revocación de acceso. Ahora verifica que el 401 conserva la programación, que 403 y 404 la retiran cuando se confirma la pérdida de acceso y que el cierre real limpia mediante `bind(null)`. La prueba de borrado nativo tardío ahora exige que la marca permanezca hasta que el borrado se resuelva o una nueva activación se confirme.

### Archivos modificados

- `frontend/lib/core/reminders/mobile_push.dart`
- `frontend/lib/core/reminders/reminder_service.dart`
- `frontend/lib/features/medications/medications_panel.dart`
- `frontend/lib/features/notifications/reminder_settings.dart`
- `frontend/lib/main.dart`
- `frontend/test/medications_test.dart`
- `frontend/test/mobile_notices_test.dart`
- `frontend/test/reminder_service_test.dart`
- `frontend/docs/modulos/avisos.md`

**Autoevaluación de responsabilidad y calidad.** Se usaron las dependencias existentes. La evidencia local cubre los tres fallos y el regreso antes de recuperar sesión. La validación física sigue pendiente para el cierre de QA.

