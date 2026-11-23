# Alegrías 📰

## Comportamiento y diseño

El perfil Adulto mayor abre **Alegrías 📰** desde la barra inferior o desde
Inicio → Mi espacio. La barra tiene seis destinos en este orden. Inicio,
Familia, Fotos, Juegos, Alegrías y Más. Ambas entradas seleccionan el índice
11. La entrada de Mi espacio conserva la clave `elder-news`. En anchos menores de
480 px lógicos se limita el escalado de las etiquetas de la barra al 100 %
para que cada nombre quepa en una línea. El contenido sigue la escala del
sistema. El encabezado muestra «Buenas noticias para tu día» y la fecha local
en español.

- Menos de 600 px lógicos. Una columna. Al seleccionar una tarjeta, aumenta
  el tamaño del título y el resumen sin cambiar el desplazamiento.
- De 600 a menos de 840 px. Cuadrícula de dos columnas.
- Desde 840 px. El índice ocupa el 40 % y el panel de lectura el 60 %.
  Cada fila del índice tiene emoji, categoría y un título de hasta dos líneas.
  La primera lleva la insignia «⭐ Alegría del día». La selección se distingue
  por el borde teal y el fondo tintado. Se puede elegir con toque o con Tab y
  Enter. El encabezado agrupa subtítulo y fecha en una línea cuando caben y
  coloca las acciones a la derecha.
- El panel de lectura empieza con la primera noticia y solo en esa selección
  muestra el rótulo grande «Alegría del día». Usa título de 34 px y resumen de
  24 px lógicos. Sus acciones quedan fijas debajo del texto desplazable.
  El desplazamiento se conserva cuando cambia la reproducción de la misma noticia.
- El ancho de contenido se limita a 1280 px lógicos y se centra.

El apartado usa Nunito Sans del tema compartido y fondo crema. En teléfono
y tablet vertical, las tarjetas son blancas y la primera se destaca en dorado.
En dos paneles, el dorado se usa en la insignia y en el detalle de la primera noticia.
Cada categoría combina un emoji con su nombre visible y una etiqueta para
el lector de pantalla. Cada tarjeta muestra título, resumen, fuente y fecha
local de publicación. «Escuchar» y «Leer la nota» quedan en fila si el
ancho y la escala de texto lo permiten. El texto base parte en 20 px
lógicos y los botones tienen una altura mínima de 64 px.

Se puede actualizar con un botón o arrastrando desde arriba. La carga usa
esqueletos estáticos. Los estados vacío, error, falta de conexión y acceso
denegado se anuncian como regiones activas y ofrecen volver a cargar. Los
controles de Material admiten foco y activación por teclado. Los cambios de
estado de las tarjetas respetan la opción del sistema para reducir movimiento.

## Contrato

`GET /api/v1/content/news?limit=20&locale=es` usa la autenticación de
`ApiClient`. El repositorio solicita `/content/news`, y `ApiClient` agrega
`/api/v1`. Se acepta `{"items": [...]}` o una lista JSON directa. Los campos
son `id`, `title`, `summary`, `source_name`, `source_url`, `published_at`
y `category`. Admite dos campos opcionales. `image_url` debe ser HTTPS, con
host válido, sin credenciales y de hasta 2048 caracteres. `image_credit`
admite texto de hasta 160 caracteres. Cada campo inválido se ignora por
separado y conserva la noticia.

Se descartan las entradas sin título, URL HTTPS con host y sin credenciales
o fecha ISO con zona. Las fechas de calendario inválidas también se descartan.
La autorización y la aprobación editorial siguen en el servidor. El cliente
muestra el contenido recibido. El parser, la pantalla y el adaptador validan
el enlace HTTPS sin credenciales antes de abrirlo.

## Lector integrado e imágenes

«Leer la nota» intenta `LaunchMode.inAppBrowserView` con `url_launcher`.
Usa Chrome Custom Tabs en Android o `SFSafariViewController` en iOS. Si el
modo integrado no está disponible o falla, se intenta abrir en el navegador
externo. Si ambos intentos fallan, la pantalla muestra un aviso. El manifiesto
Android declara `android.support.customtabs.action.CustomTabsService` en
`<queries>` para detectar el soporte de Custom Tabs en Android 11 y posteriores.

La tarjeta y el panel de lectura muestran la imagen arriba, con marco 16:9,
recorte `cover` y esquinas de 24 px lógicos. El marco reservado mantiene su
tamaño durante la carga y muestra el emoji de la categoría si la imagen falla.
Las noticias sin URL válida conservan el emoji en su ubicación habitual.
El crédito se muestra debajo del marco cuando existe, con texto de 20 px.
La descripción de accesibilidad usa el título de la noticia. La decodificación
limita el ancho a 1600 píxeles y se ajusta al tamaño renderizado. El índice
horizontal conserva sus filas compactas con emoji y categoría.

**Privacidad.** El dispositivo descarga la imagen directamente desde el
servidor de la fuente. Ese servidor recibe la solicitud de imagen y la
dirección IP asociada. La app realiza la descarga sin adjuntar el token
de sesión de AgeCare. `newsImageSourceProvider` permite sustituir el origen
por una imagen en memoria durante las pruebas.

## Voz

`newsFeedProvider`, `newsSpeakerProvider` y `newsUrlOpenerProvider` siguen
siendo inyectables. «Escuchar todas» empieza por la primera noticia y avanza
solo cuando el motor informa que terminó la anterior. «Escuchar» inicia la
lectura de una tarjeta. En ambos casos el motor recibe únicamente título,
resumen y fuente.

La barra fija anuncia «Leyendo» o «En pausa» con el título activo. Incluye
Anterior, Pausar/Reanudar y Siguiente. Se resalta la noticia correspondiente.
El área de contenido termina donde empieza la barra y reserva su altura real,
incluidas las variaciones por escala de texto. En horizontal, las acciones
del panel de lectura quedan dentro del área superior al reproductor.
Reanudar usa la función de continuación del motor. Al llegar al final de la
lista termina la lectura.

Los comandos se serializan por contenedor. La notificación de fin viaja por
separado para que la cola siga aceptando Pausar y Detener durante la locución.
Cambiar de pestaña o sesión, actualizar el feed y pasar a segundo plano
invalidan la reproducción y las notificaciones de la locución anterior.
Si falta voz en español o falla el motor, se muestra un aviso y se ocultan
los controles de voz. El comportamiento nativo de pausa y reanudación depende
de la plataforma y del motor instalado.

## Verificación de esta entrega

- `flutter analyze --no-pub` en `codigo/frontend`. **0 incidencias**, código 0.
- `flutter test --no-pub --reporter expanded` en `codigo/frontend`.
  **170 aprobadas y 0 fallidas**, código 0. Incluye 56 casos de
  `news_screen_test.dart` y 15 de `elder_menu_test.dart`.
- El contenedor real de navegación se probó en 360×740, 800×1280 y 1280×800
  a escala 100 % y 200 %. Se comprobó el orden de los seis destinos, el
  ancho de las etiquetas, los objetivos táctiles, el acceso desde la barra
  y desde Mi espacio y los cinco destinos de los otros perfiles.
- La detección del modo integrado y el respaldo externo se probaron con
  un lanzador simulado. Las pruebas de widgets decodificaron una imagen en
  memoria, reprodujeron un fallo de decodificación y comprobaron el emoji,
  el tamaño del marco y el crédito en el panel de lectura.
- Se mantienen los casos anteriores a escala 100 % y 200 % en 360×740,
  800×1280, 1024×768 y 780×360 con datos ficticios y voz simulada.
- A escala 100 % en 1024×768, 1280×800 y 1366×1024 se verificaron cuatro
  filas completas sin desplazar, encabezado de dos líneas, selección y
  rótulo destacado único. En los mismos tamaños a escala 100 % y 200 % se
  verificaron las acciones por encima del reproductor, con un resumen largo
  y un marco de prueba que reserva espacio para las barras de la app.
  La selección con Tab y Enter se verificó en 1024×768.
- El contraste calculado del texto blanco sobre el botón teal es 5,01:1.
  El texto secundario alcanza 5,38:1 sobre crema y 4,96:1 sobre dorado.
- `flutter.bat` del SDK original se bloqueó en la caché no escribible. El
  análisis y las pruebas se completaron con el ejecutor de Flutter 3.47.9
  de una copia temporal del SDK local y los paquetes ya instalados.
- Queda pendiente verificar Custom Tabs y Safari en ejecución nativa, la
  descarga desde una fuente real y la revisión visual de esta compilación
  en emulador y dispositivos físicos.
