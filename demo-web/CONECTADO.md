# Primera integración web con el backend

Ruta de prueba: `/conectado`. Root Directory sigue siendo `demo-web`; no requiere variables nuevas en Vercel.

## Implementado en esta ruta

- Registro y login de cuentas reales de prueba en el backend; credenciales ficticias para este piloto.
- Listado paginado de adultos mayores por membresía y creación de ficha básica en PostgreSQL.
- Consulta de las condiciones/notas registradas y respuesta del asistente NVIDIA configurado en Render.
- Estados de espera/error, sesión expirada, salida y preferencias de tema/tamaño de texto.
- Token en memoria solamente: una recarga requiere iniciar sesión de nuevo. No hay revocación de token en servidor aún.
- Entrada con Iniciar sesión/Crear cuenta y, después, composición de la interfaz original: Inicio, Salud, Rutina, Familia, Cuidadoras y Más. Reutiliza styles.css y el logo original.
- Salud muestra las fichas básicas y notas reales; Más abre el asistente, la cuenta y accesibilidad. Inicio usa el nombre y notas de la ficha seleccionada, sin precargar medicinas, constantes ni personas ficticias.
- Tres juegos locales existentes: puntos, rompecabezas de 4/9 piezas y diferencias. No envían datos ni producen resultados clínicos. Los controles admiten teclado/toque y el rompecabezas también arrastre.
- Navegación inferior en móvil/tableta y lateral en escritorio. Con texto grande, el menú inferior se despliega mediante Secciones para no cubrir el contenido.

No funcionan aquí las credenciales públicas del MVP visual: primero se registra una cuenta mediante el formulario conectado. Los roles médicos/cuidadoras, las invitaciones, salud detallada, documentos, calendario, chat y notificaciones persistentes no están implementados en el backend actual. Recuperación/verificación de correo y consentimientos para uso de datos reales siguen pendientes. Usar exclusivamente información ficticia.

Las secciones que dependen de esos módulos presentan En preparación y explican sus límites. Su presencia en el menú no significa que ya estén operativas. Este PR integra la composición visual con los servicios actuales; no completa las funciones del producto ni genera una APK.

## Conexión y privacidad

`vercel.json` reenvía `/api/v1/*` al destino HTTPS fijo `https://agecare-backend-vhog.onrender.com/api/v1/*`. El navegador consulta su propio origen: también funciona en Preview sin agregar dominios arbitrarios al CORS del backend. Nunca se envía una clave NVIDIA desde el frontend. Authorization contiene solo el token de la cuenta autenticada. Cache-Control y los controles CDN se configuran en no-store.

La ruta conectada permite `connect-src 'self'`. El MVP visual mantiene su CSP sin conexiones y sus archivos de logo/chat. No se debe agregar '*' a CORS ni poner claves privadas en el repositorio. La aplicación Android deberá consultar directamente el backend con el origen ya autorizado `https://localhost`; esta entrega web no genera una APK.

El limitador del backend sigue por IP/proceso. Al usar un proxy, verificar el tratamiento de IP de origen y mejorar el límite por cuenta antes de ampliar el uso; no habilitar confianza indiscriminada en cabeceras de proxy. Los formularios no hacen reintentos automáticos de escrituras: ante un timeout, actualizar el listado antes de repetir un alta.

## Revisión en Preview

1. Abrir la URL del Preview seguida de `/conectado` e iniciar sesión en Vercel si solicita acceso. Las solicitudes usan `credentials: 'same-origin'` para conservar la cookie de protección del Preview dentro del mismo origen; el token de AgeCare continúa en memoria.
2. Registrar nombre/correo ficticios y contraseña propia de prueba.
3. Añadir una ficha ficticia con fecha y hora de control en sus notas.
4. En Inicio comprobar la ficha seleccionada. Abrir Más → Asistente, consultar y comprobar contra las notas originales.
5. Salir e iniciar sesión de nuevo para verificar que la ficha persiste.
6. Comprobar en otra cuenta que no aparece esa ficha.
7. Más → Accesibilidad: tema oscuro y texto al 200 %. En texto grande usar Secciones para navegar.
8. Más → Diversión: completar puntos, rompecabezas y diferencias. Visitar las otras secciones y comprobar su estado En preparación.

Verificación local de este incremento: 50 pruebas Node existentes aprobadas y recorrido Playwright con API simulada a 390×844, 1024×768 y 1280×900. Incluye registro/login, alta, selección, IA, 401, salida durante consulta, tokens no persistidos, navegación, cuenta, preferencias y los tres juegos. La integración real del Preview requiere comprobación manual del usuario; el agente tiene bloqueado el acceso a Vercel por una preferencia guardada.

Los tests de navegador locales usan respuestas simuladas; deben complementarse con la verificación del Preview y la prueba HTTP real que ya pasó en el backend. Las tres consultas de IA previas no constituyen validación clínica ni demuestran resistencia general a inyección de instrucciones.
