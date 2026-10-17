# Despliegue de la web en Vercel

## Configuración del repositorio actual

- Repositorio: `waltZk8/AgeCare-Frontend`.
- Root Directory: `demo-web`.
- Framework Preset: `Other`; sitio estático sin migración de framework.
- Producción: rama `main`; las ramas de PR pueden generar Preview.
- Configuración de rutas y cabeceras: [vercel.json](../demo-web/vercel.json).

La raíz `/` redirige a `/conectado`. `/presentacion` conserva el prototipo local. El nombre de carpeta `demo-web` es una ruta histórica de despliegue, no un indicador de que todo el sitio use datos simulados.

## API y secretos

Las solicitudes `/api/v1/*` se reenvían al destino fijo de Render. El navegador consulta el origen de la web; no necesita claves NVIDIA, Brevo, PostgreSQL ni un destino arbitrario de API en el frontend.

`/conectado` permite conexiones al mismo origen y declara respuestas privadas sin caché. El prototipo conserva una política sin conexiones externas. No relajar CORS/CSP para resolver protección de Preview o permisos de cuentas.

## Comprobación del despliegue

1. Revisar el commit y las dependencias del PR. Si incorpora rutas API nuevas, publicar y comprobar primero el backend.
2. Esperar el resultado de Vercel y abrir el Preview. Puede requerir autenticación de Vercel según su protección; eso es distinto del login de AgeCare.
3. Comprobar carga de HTML, CSS, módulos y logo; luego el recorrido afectado con datos ficticios y perfiles autorizados/ajenos.
4. Confirmar producción después de fusionar. Un estado de despliegue exitoso no prueba todos los recorridos autenticados.

La revisión documental no cambia `vercel.json`, dependencias, código de aplicación ni configuración de servicios. Pulsera permanece en el [PR #8](https://github.com/waltZk8/AgeCare-Frontend/pull/8), en borrador y dependiente de Backend #10.

## Android

Publicar la web no compila ni valida una APK. La base Flutter y el empaquetado Android tienen tareas pendientes de integración y prueba; ver [arquitectura](arquitectura.md).
