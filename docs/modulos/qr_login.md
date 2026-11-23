# Acceso del Adulto mayor con QR

## Vincular desde el inicio de la familia

La familia crea su cuenta, verifica el correo e inicia sesión. En Inicio,
**Agregar a mi familiar mayor (escanear su QR)** abre la cámara. Tanto este
lector como el del círculo aceptan exclusivamente `agecare://elder-join?c=`
seguido de 43 caracteres ASCII del alfabeto base64url. Si se deniega el
permiso, la pantalla indica cómo habilitar la cámara en ajustes.

Tras el escaneo se abre **Registrar a tu familiar**. El nombre y la fecha
de nacimiento son obligatorios. Sexo, padecimientos y notas son opcionales.
Guardar crea la ficha con `POST /patients` y vincula la tablet con
`POST /patients/{id}/elder-pairings/claim`. **Ya tengo su círculo** permite
elegir una ficha propia y enviar únicamente el claim. El servidor comprueba
la propiedad. Al reconectar una cuenta asistida, revoca las sesiones anteriores.

La confirmación familiar indica que el servidor aceptó el claim. La tablet
recibe la sesión en su siguiente sondeo. Si la creación ya fue confirmada,
un fallo al conectar permite reintentar con la misma ficha. Si se abandona
la pantalla después de crearla, se puede recuperar desde **Ya tengo su círculo**.
Ante una respuesta perdida, comprueba primero el estado de la tablet.

El código solo se conserva en memoria durante el flujo, hasta 15 minutos
desde la lectura. El servidor cuenta la vigencia desde su emisión y puede
rechazarlo antes. Ante un código vencido o usado, se solicita otro QR. Un
conflicto de vinculación, la falta de permisos, el límite de intentos y un
fallo de red tienen mensajes diferenciados.

## Acceso desde la tablet

Al pulsar **Soy adulto mayor: entrar con código QR**, la tablet solicita
`POST /elder-pairings/device`. Muestra el QR y el código de 12 dígitos.
El adulto mayor solo necesita mostrar la pantalla.

El familiar responsable abre el círculo de la persona, pulsa **Escanear al
adulto mayor** y apunta al QR de la tablet. El lector acepta
`agecare://elder-join?c=<claim_code>`. Si la cámara falla, el familiar puede
escribir los 12 dígitos. La app envía el código con su sesión familiar a
`POST /patients/{id}/elder-pairings/claim` y muestra la confirmación.

La tablet mantiene el `poll_token` en memoria y lo envía en el cuerpo de
`POST /elder-pairings/device/poll` mientras espera. El sondeo se suspende en
segundo plano. La respuesta `claimed` proporciona la sesión de un solo canje.
La app guarda sus tokens en Secure Storage y abre la interfaz del adulto mayor.

## Respaldo desde el teléfono familiar

Desde **Más → Mi círculo** o la pestaña de integrantes del círculo,
**Conectar al adulto mayor con un QR** abre la pantalla del familiar dueño.
La API vuelve a validar identidad, rol y propiedad. El cliente consulta
`GET /patients/{id}/elder-pairings/current` y comprueba en
`GET /patients/{id}/members` si hay un miembro con rol Adulto mayor.
Al pulsar **Generar código**, el familiar crea el QR de respaldo con
`POST /patients/{id}/elder-pairings`.

La respuesta de creación se usa para mostrar un QR negro sobre blanco,
los 12 dígitos agrupados de cuatro en cuatro y el tiempo hasta
`expires_at`. Generar otro código reemplaza el anterior. Cancelarlo usa
`DELETE /patients/{id}/elder-pairings/current`. Mientras la pantalla está
activa se consulta el estado cada cinco segundos, sin solapar consultas.
Al salir se cancela el sondeo y en segundo plano se suspende y se oculta
el código. El estado de canje confirmado se anuncia en pantalla.

Un código pendiente generado en otra pantalla o en otro dispositivo no
se puede recuperar del GET. El familiar puede decidir si lo conserva,
lo cancela o genera otro. Las respuestas 403 y 404 muestran un mensaje de
acceso y 429 explica el límite de cinco emisiones por hora. Los fallos de
conexión ofrecen reintento. El vencimiento se aplica también con el reloj local.

Con evidencia de canje y de una membresía actual se ofrecen reconexión y
retiro. El aviso de retiro explica que afecta a quien tiene ahora el rol
Adulto mayor y pide confirmar que esa persona entra por QR. El retiro
confirmado llama a `DELETE /patients/{id}/members/elder`. El servidor
revoca la sesión y quita el acceso al círculo.

## Usar el código de respaldo en la tablet

Si la familia muestra un código, la tablet ofrece dos acciones bajo su propio QR.
La cámara se activa al elegir **Abrir cámara**. Se admite exactamente
`agecare://pair?c=<43 caracteres ASCII base64url>`, con un único parámetro.
Los demás datos se descartan en el dispositivo. El teclado numérico
admite 12 dígitos y conserva los ceros iniciales. Sigue disponible si se
deniega el permiso o falla la cámara.

`POST /elder-pairings/redeem` envía solo `code` y no usa el Bearer de otra
sesión. Usa la respuesta de login para guardar únicamente los tokens de
sesión con Secure Storage. `GET /users/me` recupera el nombre. Para un
fallo temporal de ese GET se permite entrar con el nombre de pantalla
«Adulto mayor» y se recupera el nombre al restaurar la sesión. Un rechazo
de sesión o una discrepancia de identidad limpian los tokens locales.

El perfil Adulto mayor y el dominio reservado `assisted.agecare.invalid`
identifican la cuenta asistida con el contrato actual. Los datos de
sesión y `GET /users/me` carecen de `account_kind`. La app no cambia
`email_verified`, habilita el círculo asistido y omite el correo sintético,
la confirmación y la invitación por correo en Perfil o Más. Al volver al
login tras cerrar una sesión asistida, se indica cómo volver a mostrar el QR. También se distinguen
el código vencido o inválido, el límite 429, la falta de conexión y
`PAIRING_DISABLED`.

## Privacidad y alcance

- El secreto del QR permanece en memoria. No se escribe en el
  almacenamiento, en la URL de una pantalla, en analítica, ni en
  registros de diagnóstico. El copiado explícito coloca solo el código
  numérico en el portapapeles del sistema.
- La app no genera capturas de este flujo. El propietario del dispositivo
  y las herramientas del sistema pueden capturar lo que está en pantalla.
- El enlace se interpreta en la cámara interna. Esta versión carece de
  registro de enlaces profundos en el sistema operativo. Tampoco envía
  datos del dispositivo ni correo para entrar.
- `GET current` describe el último emparejamiento y `GET members` omite
  el tipo e identificador del miembro. Un canje histórico no acredita
  por sí solo que el integrante actual siga siendo la misma cuenta
  asistida. Para identificar esa condición sin inferencias hace falta
  que el backend exponga la vinculación actual y que permita condicionar
  el retiro a esa identidad.
- Android solicita cámara con hardware opcional. iOS informa el motivo
  del permiso al acceder a la cámara. Se mantiene el teclado como respaldo.
