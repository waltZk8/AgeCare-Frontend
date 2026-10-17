> **Documento histórico.** Describe una entrega anterior; sus pendientes, pruebas e instrucciones no representan el estado actual. Consultar el [índice vigente](../README.md). Los enlaces históricos apuntan a la revisión conservada.

# Primera integración web con el backend

El estado del producto y el orden de integración están en [docs/PLAN_INTEGRACION.md](https://github.com/waltZk8/AgeCare-Frontend/blob/6c7b659a600a3095cb47f4f42181a45badc0e831/demo-web/docs/PLAN_INTEGRACION.md). El incremento de marketplace del 15 de octubre se documenta en [docs/MARKETPLACE.md](https://github.com/waltZk8/AgeCare-Frontend/blob/6c7b659a600a3095cb47f4f42181a45badc0e831/demo-web/docs/MARKETPLACE.md): catálogo voluntario y consultas privadas persistentes. La rutina compartida añade actividades por fecha/hora y cumplimiento: ver [docs/RUTINA.md](https://github.com/waltZk8/AgeCare-Frontend/blob/6c7b659a600a3095cb47f4f42181a45badc0e831/demo-web/docs/RUTINA.md). La existencia de una función en la presentación local no acredita su integración con el servidor. Las secciones fechadas más abajo conservan la evidencia de cada entrega.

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

No funcionan aquí las credenciales públicas del MVP visual: primero se registra una cuenta mediante el formulario conectado. El incremento de perfiles/círculo requiere el PR correspondiente del backend. Incluye cuatro perfiles declarados, confirmación de correo, invitaciones ligadas al destinatario y chat textual guardado en la base. Elegir un perfil no concede acceso a una ficha: el familiar responsable asigna la membresía. La habilitación profesional del perfil Médico no está validada.

Salud detallada, documentos, actividades de rutina, marketplace, mensajes de audio y notificaciones push siguen pendientes. Los controles por fecha/notas, la galería del círculo y la lectura local se describen en la actualización del 15 de octubre al final. Recuperación de contraseña y consentimientos para uso de datos reales también siguen pendientes. Usar exclusivamente información ficticia durante estas pruebas.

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

## Perfiles, correo y conversación: actualización del PR #2

- El registro indica qué perfil se elige y cómo se accede a un círculo. El perfil actual se muestra también en móvil y en Mi cuenta; cada ficha usa su membresía real.
- Mi cuenta permite pedir otro correo y aceptar el código de invitación después de confirmarlo. Mi círculo muestra integrantes y permite al responsable generar invitaciones de un solo uso, ligadas a correo/rol y válidas siete días.
- El enlace de correo utiliza un fragmento que se retira del historial. Funciona también si la aplicación estaba abierta; confirmar no inicia sesión por sí solo.
- Familia/Equipo abre un chat compartido textual con actualización cada cinco segundos mientras la sección está abierta. Autor/rol se obtienen del backend; el navegador no puede suplantarlos. Al salir se borran los mensajes y códigos mostrados y se vuelve a Iniciar sesión.
- Se corrige la omisión de los estilos de juegos. games.css deriva de las reglas originales y presenta un tablero a la vez, posiciones correctas y el paisaje en las piezas. Se revisaron capturas de puntos, puzzle y diferencias; no solo clics sobre botones.
- Se retiró “de prueba” de las etiquetas de nombre/ficha, pero el aviso de usar información ficticia sigue vigente para este piloto.

**Dependencia obligatoria:** desplegar primero el nuevo backend. El envío externo no se habilita hasta que el usuario configure Brevo y un remitente verificado en Render. La interfaz distingue enviado, fallo, espera de reenvío y servicio no configurado; no simula la llegada de correo.

Al publicarse este incremento, el dominio raíz redirige temporalmente a `/conectado`, para entrar directamente a Iniciar sesión/Crear cuenta. La presentación original con sus accesos simulados se conserva en `/presentacion`; sus archivos y funciones locales no se modificaron.

Prueba integrada local aprobada con API real y SQLite efímera: cuatro registros/perfiles, confirmaciones de enlace, aceptación de invitaciones, cuatro integrantes intercambiando mensajes, consulta desde las cuatro sesiones, reingreso con fichas/mensajes conservados y juegos de Adulto mayor. Se sustituyó solamente el proveedor de correo; no se envió correo real ni se conectó esta prueba a Neon.

Los tests de navegador locales usan respuestas simuladas; deben complementarse con la verificación del Preview y la prueba HTTP real que ya pasó en el backend. Las tres consultas de IA previas no constituyen validación clínica ni demuestran resistencia general a inyección de instrucciones.

## Diagnóstico de espera en el acceso

El cliente distingue timeout de inicio de sesión, registro, consulta y guardado. Un registro con respuesta incierta pide intentar iniciar sesión antes de volver a crearlo; no se reintentan escrituras automáticamente. Las respuestas HTML 502/503/504 de una pasarela muestran el estado HTTP sin atribuir el fallo a la contraseña. Se aprobaron las ocho pruebas enfocadas de `connected-api.test.mjs` y `git diff --check`. Este ajuste de mensajes no demuestra que el problema de conectividad del despliegue esté resuelto.

## Chat y asistente visibles — siguiente incremento

La navegación identifica el Chat y el responsable puede abrir invitaciones desde esa pantalla. El número de integrantes y el estado de un círculo con una sola persona proceden de la API; no se precargan conversaciones de la presentación. El chat sigue compartiendo texto entre las cuentas autorizadas. Mensajes de audio, adjuntos dentro del chat y el marketplace real permanecen pendientes; la galería familiar es una sección independiente.

Una respuesta 401 durante la consulta de mensajes o integrantes devuelve al acceso y limpia la sesión visible, incluso cuando el cliente ya canceló las solicitudes al borrar el token. Las respuestas tardías de otro círculo no sobrescriben su resumen de integrantes.

El botón flotante Asistente IA abre la consulta de la persona seleccionada. Se sitúa sobre la navegación móvil, desaparece fuera de sesión y cuando el asistente ya está abierto, y mantiene tamaño táctil con texto grande. Las preguntas sugeridas rellenan el campo para revisar/editar antes de enviar; tocar una sugerencia no consulta automáticamente al proveedor. Esta mejora de acceso no incorpora memoria conversacional ni nuevas fuentes de datos.

Verificación de este incremento: 52/52 pruebas Node aprobadas, QA local de acceso/navegación/preguntas/estado vacío a 390×844, 1024×768 y 1280×900, tema oscuro y texto al 200 %. Se repitió el recorrido de cuatro cuentas con API/base efímera reales y correo sustituido: confirmaciones, invitaciones, mensajes compartidos y persistencia al reingresar. Las capturas se revisaron localmente; esto no acredita validación en dispositivos físicos ni el fallo concreto comunicado por Walter en producción.

QA reproducible de interfaz: `node scripts/qa-connected-navigation.cjs` desde `demo-web`, con Playwright disponible y `QA_OUTPUT_DIR` apuntando fuera del repositorio. `PLAYWRIGHT_MODULE` permite indicar una instalación existente de Playwright. Usa un servidor local y API simulada; no registra cuentas, manda correos ni consulta NVIDIA en producción.

## Fotos, controles y lectura — 15 de octubre de 2026

Este incremento requiere desplegar primero [AgeCare-Backend PR #7](https://github.com/waltZk8/AgeCare-Backend/pull/7) y su migración `shared_care_20261014`. No necesita variables nuevas. Todavía no acredita funcionamiento en producción ni genera una APK.

- Rutina/Mi día y Agenda abren Controles: fecha y notas, sin archivos, horas ni recordatorios. Familia, Cuidador y Médico del círculo pueden crear, editar y eliminar; Adulto mayor consulta. Se comprueba la versión al modificar para evitar sobrescribir cambios ajenos. El listado se actualiza cada 15 segundos mientras está abierto y sin un borrador en edición; también dispone de Actualizar.
- Más → Fotos permite al familiar publicar JPEG/PNG/WebP con descripción. Los integrantes autorizados ven la galería del mismo paciente. El navegador reduce la imagen y el servidor vuelve a validarla/normalizarla; no hay URL pública. El autor familiar o responsable pueden eliminarla tras confirmación. Se borra la imagen visible al salir/cambiar de paciente. Límite piloto: 20 fotos por círculo y 200 globales; los JPEG se guardan en PostgreSQL. Ampliar el volumen requiere almacenamiento de objetos privado.
- Más → Diversión recupera seis chistes y su botón de escucha. Escuchar pantalla, Detener, Escuchar mensaje y Escuchar respuesta usan la voz española local del dispositivo, tras pulsar el botón. Si no hay voz local compatible, informa el límite; no reproduce ni envía texto a un servicio externo automáticamente.
- El contenido móvil tiene desplazamiento interno y cabecera estable; la navegación enfoca el título sin desplazar la ventana. Los juegos y los chistes conservan la posición al interactuar. Se mantiene el logo, tema y texto ajustable, así como la entrada Iniciar sesión/Crear cuenta.
- El asistente puede consultar hasta 20 controles del paciente ordenados por fecha descendente, además de ficha/notas. No recibe las fotos ni crea controles a partir de una respuesta.

Verificación: 53/53 pruebas Node y 48/48 pruebas Python. Recorrido local con API y SQLite efímeras reales entre Familia y Adulto mayor: registro, confirmación, invitación, alta/edición de control, lectura desde otra cuenta, carga/lectura/eliminación de foto, cancelación de borrado, permisos y limpieza al salir. Correo y síntesis de voz sustituidos en esa prueba; no se enviaron correos ni se usaron Neon/NVIDIA. QA de navegación adicional con API simulada incluye secciones pendientes, sesión expirada y salida durante consulta.

Se revisaron 360×780, 390×844, 1024×768, 1280×900 y 844×390, sin desbordamiento horizontal ni desplazamiento de la ventana móvil; texto al 200 % y tema oscuro. No se verificó sonido en teléfono físico, WebView Android ni concurrencia real PostgreSQL. Revisar manualmente ambos perfiles en Preview después de desplegar el backend.

Para repetir el recorrido integrado: `node scripts/qa-shared-care.cjs` desde `demo-web`, con `PLAYWRIGHT_MODULE`, `QA_OUTPUT_DIR` externo y `QA_BACKEND_URL` apuntando exclusivamente al servidor de pruebas local. Requiere base efímera limpia y el sustituto de correo `/__qa/mail`; no instalar ese endpoint en producción.
