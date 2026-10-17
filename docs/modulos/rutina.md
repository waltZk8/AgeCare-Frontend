# Rutina conectada — 15 de octubre de 2026

**Estado:** publicado mediante Frontend #7 y Backend #9. Conserva resultados de las pruebas del incremento del 15/10; no certifica ejecución en dispositivo físico. [Índice](../README.md) · [Estado actual](../estado-y-plan.md).

Rutina/Mi día muestra actividades por fecha; Más → Controles conserva el registro simple de controles médicos con fecha/notas. Más incluye una entrada a Rutina para el perfil Médico. El cuidador sin círculo sigue en su vista de incorporación y no puede abrir herramientas de cuidado.

Familia, Cuidador y Médico pueden añadir/editar/eliminar actividades del círculo; el Adulto mayor puede consultarlas y marcar cumplimiento. Se muestra estado, hora y notas de forma segura como texto. Crear/editar usa un diálogo; eliminar requiere confirmación. Las marcas de otra persona no se deshacen desde Adulto mayor. Una actividad realizada debe volver a Pendiente antes de editar el contenido.

Horario explícito de Santiago, almacenado como instante UTC por el servidor. Los botones de día y el selector no dependen de la zona del navegador. Día actual calculado en America/Santiago. La API rechaza horas inexistentes o repetidas del cambio de hora. Sin recurrencias ni recordatorios automáticos en esta entrega.

El listado se actualiza manualmente y cada 15 segundos mientras está visible, sin operación activa ni diálogo abierto. Mantiene la posición y no reconstruye botones si no hubo cambios. La sesión y paciente descartan respuestas tardías y limpian contenido al salir. Los reintentos de alta conservan una clave mientras el contenido sea idéntico. Versiones evitan sobrescribir cambios ajenos.

El asistente incluye hasta 20 actividades del círculo desde el día de referencia hasta antes de siete días después; sus fuentes indican el alcance. No recibe todo el historial ni registra cambios.

## Verificación

53 pruebas Node existentes y 61 Python en backend aprobadas. QA con API/base locales reales, Familia y Adulto mayor, correo y síntesis sustituidos: crear, marcar realizada, volver a pendiente, editar, reingresar, cancelar/confirmar borrado y comprobar cambios desde otra cuenta. Texto con etiqueta HTML se presenta como texto. Regresión de navegación, acceso, IA simulada, juegos, preferencias y 401 aprobada.

Captura de Rutina revisada a 1024×768; recorrido de regresión a 390×844, 1024×768 y 1280×900. Se conserva la navegación y layout de app con texto ajustable. No acredita teléfono físico, WebView Android o lectores de pantalla reales.

Repetir desde demo-web: `node scripts/qa-shared-care.cjs`, con PLAYWRIGHT_MODULE, QA_OUTPUT_DIR externo y QA_BACKEND_URL de servidor local efímero limpio con correo sustituido. No ejecutar contra producción ni publicar /__qa/mail. Los tests del MVP local conservan sus simulaciones y no prueban integración de módulos no conectados.

## Publicación

Requiere [Backend PR #9](https://github.com/waltZk8/AgeCare-Backend/pull/9), migración routine_20261015. Publicar backend y comprobar Live antes del frontend; no necesita variables ni servicios nuevos. Publicación registrada mediante Backend #9 y Frontend #7; el despliegue y los archivos publicados se comprobaron por separado del recorrido local. Siguen pendientes medicación, avisos, recuperación de contraseña y validación/compilación APK.
