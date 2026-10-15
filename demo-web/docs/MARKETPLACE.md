# Marketplace conectado — 15 de octubre de 2026

## Qué puede hacer cada cuenta

- Familia: Cuidadoras → catálogo con búsqueda por comuna/servicio, ficha declarada y consulta privada. En Mis consultas ve respuestas y acepta disponibilidad o descarta.
- Cuidador: Consultas → perfil propio con publicación voluntaria, disponibilidad, servicios y experiencia declarada; bandeja de consultas para responder. Puede retirar el perfil desmarcando su publicación y guardando.
- Ambas cuentas conservan el historial al volver a entrar. Aceptar o descartar cierra la consulta; aceptar no constituye un pago, contrato o incorporación al círculo. El responsable usa Mi círculo para una invitación separada.
- La sección depende del perfil de cuenta. Médico y Adulto mayor no participan en el marketplace. Los permisos se vuelven a comprobar en el servidor.

El catálogo muestra únicamente perfiles publicados por cuentas Cuidador con correo confirmado. No se precargan cuidadoras de la presentación, fotos ajenas, reseñas ni calificaciones inventadas. Por ello estará vacío hasta que un cuidador publique voluntariamente. Correo/teléfono no forman parte de la ficha del catálogo.

Una consulta por pareja Familia–Cuidador y hasta 300 mensajes en el piloto. Abrirla de nuevo muestra su historial sin duplicar el mensaje inicial. Las consultas cerradas no se reabren en esta entrega. Las consultas comerciales no incluyen el paciente seleccionado y no envían datos al asistente IA.

## Comprobaciones

- 53 pruebas Node existentes y 54 Python, incluidos seis nuevos recorridos críticos de API.
- `scripts/qa-marketplace.cjs`: tres cuentas con API/base efímeras reales y correo sustituido. Publicar, consultar, responder, cancelar/confirmar aceptación, retirar, aislamiento de tercera cuenta, reingreso y texto seguro.
- Navegación móvil 360/390, tableta 1024, escritorio 1280, oscuro y texto 200 %. Se revisaron capturas. No sustituye pruebas en teléfonos físicos.
- Se corrigió la carga inicial del perfil para que no borre texto mientras el usuario comienza a escribir. Respuestas antiguas se descartan al salir/cambiar de sección; la bandeja no reconstruye controles cuando su contenido no cambió.
- Regresión local de login/registro, fichas, IA simulada, juegos, preferencias, 401 y salida durante consulta aprobada. Los tests de la presentación local no acreditan su integración con el servidor.

Para repetir QA: servidor backend exclusivamente local con base limpia y sustituto `/__qa/mail`, `QA_BACKEND_URL=http://127.0.0.1:PUERTO`, `QA_OUTPUT_DIR` fuera del repositorio y Playwright instalado (o `PLAYWRIGHT_MODULE` apuntando a su instalación). Ejecutar `node scripts/qa-marketplace.cjs` desde demo-web. No apuntar al backend real ni instalar el endpoint del sustituto de correo en producción.

## Publicación

Requiere [Backend PR #8](https://github.com/waltZk8/AgeCare-Backend/pull/8), con migración `marketplace_20261015`. Primero comprobar Render Live y las rutas `/api/v1/marketplace` en OpenAPI; después fusionar/desplegar este frontend. Sin nuevas variables, paquetes del frontend, cuentas ni pagos.

Pendientes del producto: moderación/verificación profesional, reapertura, recuperación de contraseña, revocación de sesiones, actividades de rutina, medicación/avisos y validación APK. La publicación de este módulo no acredita esos recorridos.
