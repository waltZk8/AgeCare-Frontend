# Primera integración web con el backend

Ruta de prueba: `/conectado`. Root Directory sigue siendo `demo-web`; no requiere variables nuevas en Vercel.

## Implementado en esta ruta

- Registro y login de cuentas reales de prueba en el backend; credenciales ficticias para este piloto.
- Listado paginado de adultos mayores por membresía y creación de ficha básica en PostgreSQL.
- Consulta de las condiciones/notas registradas y respuesta del asistente NVIDIA configurado en Render.
- Estados de espera/error, sesión expirada, salida y preferencias de tema/tamaño de texto.
- Token en memoria solamente: una recarga requiere iniciar sesión de nuevo. No hay revocación de token en servidor aún.

No funcionan aquí las credenciales públicas del MVP visual: primero se registra una cuenta mediante el formulario conectado. Los roles médicos/cuidadoras, las invitaciones, salud detallada, documentos, calendario, chat y notificaciones persistentes no están implementados en el backend actual. Recuperación/verificación de correo y consentimientos para uso de datos reales siguen pendientes. Usar exclusivamente información ficticia.

## Conexión y privacidad

`vercel.json` reenvía `/api/v1/*` al destino HTTPS fijo `https://agecare-backend-vhog.onrender.com/api/v1/*`. El navegador consulta su propio origen: también funciona en Preview sin agregar dominios arbitrarios al CORS del backend. Nunca se envía una clave NVIDIA desde el frontend. Authorization contiene solo el token de la cuenta autenticada. Cache-Control y los controles CDN se configuran en no-store.

La ruta conectada permite `connect-src 'self'`. El MVP visual mantiene su CSP sin conexiones y sus archivos de logo/chat. No se debe agregar '*' a CORS ni poner claves privadas en el repositorio. La aplicación Android deberá consultar directamente el backend con el origen ya autorizado `https://localhost`; esta entrega web no genera una APK.

El limitador del backend sigue por IP/proceso. Al usar un proxy, verificar el tratamiento de IP de origen y mejorar el límite por cuenta antes de ampliar el uso; no habilitar confianza indiscriminada en cabeceras de proxy. Los formularios no hacen reintentos automáticos de escrituras: ante un timeout, actualizar el listado antes de repetir un alta.

## Revisión en Preview

1. Abrir la URL del Preview seguida de `/conectado` e iniciar sesión en Vercel si solicita acceso. Las solicitudes usan `credentials: 'same-origin'` para conservar la cookie de protección del Preview dentro del mismo origen; el token de AgeCare continúa en memoria.
2. Registrar nombre/correo ficticios y contraseña propia de prueba.
3. Añadir una ficha ficticia con fecha y hora de control en sus notas.
4. Consultar al asistente; comprobar contra las notas originales.
5. Salir e iniciar sesión de nuevo para verificar que la ficha persiste.
6. Comprobar en otra cuenta que no aparece esa ficha.

Los tests de navegador locales usan respuestas simuladas; deben complementarse con la verificación del Preview y la prueba HTTP real que ya pasó en el backend. Las tres consultas de IA previas no constituyen validación clínica ni demuestran resistencia general a inyección de instrucciones.
