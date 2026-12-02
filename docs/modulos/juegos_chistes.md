# Juegos y chistes del Adulto mayor

## Acceso

La pestaña Juegos y la entrada Entretenimiento de Mi espacio abren el mismo
hub en el índice 10. El hub muestra el Juego del día, las estrellas ganadas
y una tarjeta por actividad. La fecha local determina el destacado diario.
Las tarjetas se distribuyen en una columna en teléfono y dos cuando hay
ancho de tablet. El contenido usa Nunito Sans del tema de la app y respeta
la escala de texto del sistema.

## Chistes y narración

Don Chispa presenta los 124 textos aprobados por el propietario el
1 de diciembre de 2026, distribuidos en diez categorías. Sustituyen los
120 del banco anterior con identificadores nuevos `e20261201_…`;
las reacciones de textos retirados no se asignan a otros, y las estrellas
y el progreso de juegos se conservan. El Chiste
del día se determina por la fecha local. «Otro chiste» consume una bolsa
mezclada y guardada por cuenta. Al agotarla se mezcla el banco de nuevo,
procurando que el primero del nuevo ciclo no sea el último del anterior.
El chiste diario visible se descuenta de la bolsa una vez al día. Las
reacciones se guardan por chiste y se pueden cambiar.

«Elegir categoría» abre una lista desplazable con letra grande y botones
de al menos 64 dp. Incluye las diez categorías y la opción de ver todas.
«Otro chiste» respeta la categoría seleccionada. Cada categoría tiene
una bolsa sin repeticiones durante su ciclo, mantenida en memoria por
la sesión de la cuenta; la bolsa global continúa guardándose por cuenta. Elegir categoría
interrumpe la narración y cancelar conserva el texto actual.

Los textos provienen literalmente de `CHISTES_APROBADOS.md`; no se
incorporan sus notas ni recomendaciones. En diálogos de varios turnos,
la preparación conserva todas las intervenciones previas y el remate
es la última. La narración mantiene ese orden y su pausa anterior al
remate. Esta sustitución no cambia las 30 adivinanzas con alternativas
de la actividad independiente «Adivinanzas».

«Cuéntame un chiste» narra primero la preparación. La terminación de la
locución inicia una pausa de 800 ms, tras la cual aparece y se narra el
remate con un ritmo y tono distintos. El final tiene una expresión con
emoji y un intento de vibración suave. Con reducción de movimiento, el
cambio de expresión es instantáneo. Si falta voz española o falla el
motor, aparece una indicación para instalarla desde los ajustes y se
mantiene la lectura del texto. «Ver el remate» funciona sin audio.

El servicio inyectable usa el adaptador de `flutter_tts` compartido con
Alegrías y restaura los parámetros de audio al terminar. Prioriza
es-MX, es-US, es-419, es-CL y es-ES, y favorece voces de mejor calidad
o de red cuando el motor publica esos datos. La app serializa los
comandos e invalida la locución al salir, cambiar de sesión o pasar
a segundo plano. Una locución del motor puede depender de la conexión
si se elige una voz de red. El adaptador solo entrega el chiste o la
pregunta al motor. La calidad real depende de las voces del dispositivo
y del proveedor del motor. Una voz de actor requeriría un servicio en
la nube fuera del alcance de esta entrega.

## Juegos y progreso

- **Conecta los puntos** incluye seis figuras con cinco a diez puntos.
- **Rompecabezas** ofrece tres ilustraciones dibujadas con Canvas y niveles
  3×3, 3×4 y 4×4. Las piezas se intercambian libremente, por lo que toda
  mezcla se puede resolver. La vista de ayuda muestra la ilustración completa.
- **Encuentra las diferencias** tiene cinco escenas con tres cambios
  cada una y pistas que señalan un cambio pendiente.
- **Memoria de parejas** tiene niveles de 3, 6 y 8 parejas y temas de
  frutas, animales y objetos de casa. Las cartas distintas esperan a que
  la persona las vuelva a tapar.
- **Adivinanzas** incluye 30 preguntas originales con tres alternativas.
  «Léemela» usa el narrador y permite seguir jugando por escrito si
  el motor no está disponible.
- **Sopa de letras sencilla** ofrece tableros 6×6 y 8×8 con tres temas.
  El generador ubica palabras completas en líneas rectas y sin compartir
  casillas. Se seleccionan ambos extremos en cualquier sentido. En anchos
  reducidos el tablero tiene desplazamiento lateral para mantener botones
  de al menos 64 dp.

Cada partida resuelta suma una estrella. Tras dos aciertos se puede sugerir
otro nivel o reto. Las partidas no tienen cronómetro ni penalización.
La bolsa, las reacciones y las estrellas se guardan por cuenta con
`FlutterSecureStorage`. Son actividades recreativas. Su puntuación carece
de finalidad clínica, terapéutica o diagnóstica.

## Verificación

Las cifras siguientes corresponden a la entrega histórica de juegos.
La verificación de la sustitución E se registra en
`codigo/INFORME_ENTREGA_E.md` y `codigo/evidencias/E/`.

- `flutter analyze --no-pub` en `codigo/frontend`. **0 incidencias**.
- `flutter test --no-pub --reporter expanded` en `codigo/frontend`.
  **200 aprobadas y 0 fallidas**. Pasaron los 170 casos previos y los 30 nuevos.
- Pruebas dirigidas de `elder_games_test.dart`, `games_logic_test.dart`
  y `jokes_narrator_test.dart`. **31 aprobadas**, incluido el caso previo
  ampliado. Se recorrieron el hub y las siete actividades a escala 200 % en
  360×740, 800×1280 y 1280×800 dp. Se verificaron la integridad del contenido,
  la bolsa al restaurar la cuenta, los tableros resolubles, la puntuación y
  los casos de error, pausa y cancelación de voz con dobles de prueba.
- Se usó la copia local de Flutter 3.47.9 con paquetes ya instalados. Quedan
  pendientes la calidad de la voz, la vibración y la reproducción nativa
  de extremo a extremo en dispositivos Android e iOS. La coexistencia con
  Alegrías se probó con el canal de voz simulado.
