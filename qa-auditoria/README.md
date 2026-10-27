# Regresión integral de la auditoría de 26/10/2026

Estas pruebas usan PostgreSQL local real y cuentas ficticias. El correo y el proveedor de IA se simulan. No acreditan recepción en bandeja ni dispositivos físicos.

## Disposición y requisitos

Clonar los repositorios como carpetas hermanas `backend` y `frontend`. Instalar Python 3.12+, Node 20+, Docker, dependencias de `backend/requirements-test.txt` y Playwright con Chromium y WebKit. Ejecutar los scripts Node desde el directorio que contiene ambos repositorios, para que la evidencia quede fuera del código. No son pruebas contra producción.

1. Crear un PostgreSQL local desechable en `127.0.0.1:55432`, base `agecare_product_qa`, usuario `agecare_test`, contraseña ficticia `local-ephemeral-test-only`.
2. Definir `DATABASE_URL=postgresql+asyncpg://agecare_test:local-ephemeral-test-only@127.0.0.1:55432/agecare_product_qa`, `DATABASE_SSL=false` y un JWT_SECRET exclusivo de pruebas. En `backend`, ejecutar `python -m alembic upgrade head`.
3. Ejecutar `python frontend/qa-auditoria/prepare_fixtures.py`.
4. Iniciar `python frontend/qa-auditoria/qa_server.py` y, en otro proceso, `node frontend/qa-auditoria/qa_front_server.cjs`.
5. Ejecutar, secuencialmente, `node frontend/qa-auditoria/flujos.cjs`, `node frontend/qa-auditoria/consultas.cjs` y `node frontend/qa-auditoria/sesiones.cjs`. Reiniciar el servidor QA antes de repetir consultas, para partir de historiales vacíos. El limitador de solicitudes sigue activo; reiniciar el servidor también reinicia sus ventanas locales.

**El servidor QA vacía y vuelve a crear sus fixtures al iniciar.** Antes de hacerlo comprueba host, puerto y nombre exactos de la base local. No admite una URL remota. No se debe publicar este servidor ni usar los correos ficticios con un proveedor real.

## Casos que cierran la regresión

- Flujos: dos familias y Adulto/Cuidador/Médico se registran y confirman por interfaz, partiendo sin fichas ni membresías. Solo se captura el enlace del proveedor simulado; ninguna membresía de estas cuentas se inserta por SQL. Incluye revisión de invitación, aceptación, segunda ficha, contexto, edición, archivo/restauración y texto al 200% en cuatro tamaños.
- Adjuntos: fotos normalizadas, audio privado, permisos del Médico, emojis, micrófono simulado Chromium. WebKit Windows se comprueba con descarga privada de audio; su reproducción no queda acreditada. Probar micrófono, reproducción y retorno desde otra app en Android/iOS físicos.
- Consultas: dos familias independientes consultan al mismo cuidador; continuación, respuesta, cierre y reapertura sin mezcla ni pérdida de textos.
- Sesiones: tres pestañas, renovación concurrente, cambio de identidad, recarga, logout antiguo frente a cookie nueva y salida sin red. El cierre local offline no se presenta como revocación remota confirmada.

Los fixtures iniciales del servidor sirven a consultas/sesiones y pruebas negativas. Son distintos de las cuentas creadas íntegramente por interfaz en `flujos.cjs`.

`node frontend/qa-auditoria/confirmacion.cjs` comprueba que repetir un enlace de correo válido ya confirmado informa éxito previo, no emite sesión y conserva una cuenta distinta sin verificarla. Los enlaces vencidos o desconocidos siguen rechazados; una invitación aceptada no puede volver a crear membresías.
