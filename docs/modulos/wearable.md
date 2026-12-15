# Reloj en AgeCare

En el inicio del círculo, el familiar propietario puede consultar la vinculación. El servidor comprueba el permiso en cada operación. El panel de signos vitales y su opción de simulación son independientes.

## Contrato móvil

La tarjeta usa el cliente autenticado de AgeCare. Lee `GET /patients/{id}/wearable/status`. El error `404 PROVIDER_DISABLED` muestra «Próximamente». El cliente solo muestra «Reloj conectado» cuando el servidor devuelve `active`. «Actualizar estado del reloj» permite consultar la confirmación del webhook.

Cuando el servidor habilita la integración, la tarjeta explica el alcance y pide una aceptación explícita. `POST .../wearable/consent` devuelve la versión aceptada. El contrato actual no expone el texto ni la versión antes de aceptar. Antes de usar datos reales, publicar el texto aprobado y permitir consultarlo con su versión antes de la aceptación. Una política ausente bloquea el alta. Con un conector disponible, `POST .../wearable` abre o recupera la vinculación y `POST .../wearable/spike-session` entrega la credencial temporal al conector en memoria. `DELETE .../wearable/consent` permite revocar también desde una instalación sin SDK.

## Conector móvil

`RealSpikeConnector` (en `lib/features/wearable/spike_connector.dart`) usa `spike_flutter_sdk` para vincular el teléfono con el JWT corto del servidor. Lee pasos y pulso, y oxígeno cuando existe la autorización ampliada. El sueño se consulta aparte con sus fases. La carga inicial cubre 2 días. Sin conector disponible, la tarjeta usa `NoopSpikeConnector` y la vinculación queda inactiva.

El manifiesto de Android declara los permisos de lectura de Health Connect para pasos, pulso, sueño y oxígeno. El teléfono debe contener los datos de la persona de la ficha: la autorización de un familiar en su propio teléfono no identifica la cuenta de salud del paciente.

## Pendiente

- Probar con un reloj físico. Hasta ahora se probó con un emulador, Health Connect Toolbox y un reloj Wear OS emulado.
- Validar HealthKit en iOS: `Info.plist` incluye el texto de uso, pero no hay prueba con datos reales.
- Declarar los usos de datos de salud en Play Console si la app se publica en la tienda.
- Completar las tres pruebas de la [guía de activación](spike_activacion.md).
