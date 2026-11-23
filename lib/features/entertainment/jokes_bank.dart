class Joke {
  const Joke(this.id, this.category, this.setup, this.punchline);

  final String id;
  final String category;
  final String setup;
  final String punchline;
}

const jokes = [
  Joke(
      'j01',
      'Abuelos y nietos',
      'Mi nieta le enseñó al abuelo a mandar un audio. Él apretó grabar y se quedó callado.',
      'Le estaba mandando un minuto de tranquilidad.'),
  Joke(
      'j02',
      'Abuelos y nietos',
      'La abuela le prestó su delantal al nieto para hacer galletas. Él se lo puso al revés.',
      'Dijo que así podía guardar las de prueba a sus espaldas.'),
  Joke(
      'j03',
      'Abuelos y nietos',
      'El nieto dibujó a su abuela con una tiara gigante y le preguntó si se parecía.',
      'Claro que sí. Así se me ve cuando me dejan elegir la once.'),
  Joke(
      'j04',
      'Abuelos y nietos',
      'El abuelo y su nieta jugaron a la tienda. Él quiso pagar la manzana con una hoja del jardín.',
      'La cajera aceptó, pero se quedó con el vuelto en otoño.'),
  Joke(
      'j05',
      'Abuelos y nietos',
      'Mi nieto me pidió una historia de dos palabras antes de dormir.',
      'Dije: «Quedan galletas». Nunca vi a un niño despertarse tan rápido.'),
  Joke(
      'j06',
      'Abuelos y nietos',
      'El abuelo le enseñó a su nieta a hacer un avión de papel. El primero aterrizó junto a la tetera.',
      'La niña anunció que el vuelo incluía servicio de once.'),
  Joke(
      'j07',
      'Abuelos y nietos',
      'La nieta hizo un carnet que decía «Ayudante oficial del jardín» y se lo dio al abuelo.',
      'Lo ascendieron por regar sin hacer olas en el charco.'),
  Joke(
      'j08',
      'Abuelos y nietos',
      'Al abuelo le tocó hacer de dinosaurio en la obra familiar. Su nieto le pasó pantuflas.',
      'Era un dinosaurio de interior. No podía dejar huellas en el pasillo.'),
  Joke(
      'j09',
      'Abuelos y nietos',
      'Mi nieta puso un letrero de «Museo» en la puerta de la cocina.',
      'Explicó que el último trozo de queque era una pieza en exhibición.'),
  Joke(
      'j10',
      'Abuelos y nietos',
      'La abuela y su nieto guardaron semillas en sobres. Él escribió «Abrir en primavera».',
      'El poroto igual pidió que le avisaran si había sol antes.'),
  Joke(
      'j11',
      'Cocina',
      'Dejé el pan amasado reposando y le pregunté cuánto le faltaba.',
      'Dijo que recién se estaba acomodando en la bandeja.'),
  Joke(
      'j12',
      'Cocina',
      'La sopa quería ser famosa y le pidió un consejo al cucharón.',
      'Primero aprende a salir bien en un plato hondo.'),
  Joke(
      'j13',
      'Cocina',
      'La ensalada llegó tarde a la mesa. Todos preguntaron qué había pasado.',
      'Se estaba poniendo el aderezo para la ocasión.'),
  Joke(
      'j14',
      'Cocina',
      'El pan tostado se puso de pie en cuanto oyó su nombre.',
      'La tostadora siempre le da una presentación con salto.'),
  Joke(
      'j15',
      'Cocina',
      'El tomate se anotó para bailar con la cebolla. Al poco rato el instructor los separó.',
      'Se estaban convirtiendo en pebre antes de aprender el paso.'),
  Joke(
      'j16',
      'Cocina',
      'Hice un queque con un hoyito en el medio y dije que era parte de la receta.',
      'El queque pidió que dejaran ese estacionamiento libre para las velitas.'),
  Joke('j17', 'Cocina', 'La harina me pidió que no la revolviera tan rápido.',
      'Todavía estaba tratando de ubicarse dentro del bol.'),
  Joke(
      'j18',
      'Cocina',
      'Una papa llegó a la once con una etiqueta de equipaje.',
      'Venía de la olla a presión y no quería otro viaje tan movido.'),
  Joke(
      'j19',
      'Cocina',
      'Le preguntaron al colador por qué conocía a todos en la cocina.',
      'Porque por ahí pasan hasta los que tienen prisa.'),
  Joke('j20', 'Cocina', 'La empanada no quiso decir qué traía dentro.',
      'Prometió contarlo en confianza con el primer mordisco.'),
  Joke(
      'j21',
      'Animales',
      'El perro del vecino consiguió asiento en la primera fila de la plaza.',
      'Le reservó el puesto a su pelota para que viera dónde iba a caer.'),
  Joke('j22', 'Animales', 'Un pudú pidió una foto con un quitasol bien grande.',
      'Quería salir de tamaño natural y con sombra panorámica.'),
  Joke(
      'j23',
      'Animales',
      'El gato se instaló frente al televisor apagado y no se movió.',
      'Estaba viendo un documental sobre él mismo en el reflejo.'),
  Joke('j24', 'Animales', 'La tortuga salió con paraguas en un día despejado.',
      'El pronóstico decía lluvia por la tarde y ella iba a casa.'),
  Joke(
      'j25',
      'Animales',
      'Un pingüino entró a una tienda y pidió algo muy informal para el fin de semana.',
      'La dependienta le ofreció andar con un ala en el bolsillo.'),
  Joke(
      'j26',
      'Animales',
      'La gallina cruzó el patio con un mapa muy detallado.',
      'Buscaba el camino más pintoresco desde el comedero hasta el maíz de al lado.'),
  Joke(
      'j27',
      'Animales',
      'Un caracol llegó a la reunión del jardín con una silla plegable.',
      'Su casa tenía de todo, pero para visitar prefería traer asiento.'),
  Joke('j28', 'Animales', 'Una abeja pidió permiso para dibujar en la huerta.',
      'La dejaron, siempre que pintara sin salirse de las flores.'),
  Joke('j29', 'Animales', 'El loro se inscribió como ayudante de biblioteca.',
      'A la primera lectura en silencio, pidió que las páginas pasaran en voz baja.'),
  Joke(
      'j30',
      'Animales',
      'El pez estrenó un sombrero en el acuario y todos lo miraron.',
      'Presumía un sombrero de burbuja, con renovación automática.'),
  Joke(
      'j31',
      'Casa y vecinos',
      'Mi vecino puso música para que sus plantas crecieran contentas.',
      'Desde entonces las enredaderas suben solo si toca una canción animada.'),
  Joke(
      'j32',
      'Casa y vecinos',
      'El cojín del sillón pidió vacaciones después de un domingo familiar.',
      'Quería ir a un lugar donde lo esperaran de pie.'),
  Joke(
      'j33',
      'Casa y vecinos',
      'La lámpara de la entrada pidió nombramiento oficial.',
      'Le dieron el cargo de recibir visitas sin moverse del enchufe.'),
  Joke(
      'j34',
      'Casa y vecinos',
      'Compré una alfombra que decía «Bienvenido». El gato pasó por encima diez veces.',
      'Pensó que cada vuelta traía una bienvenida distinta.'),
  Joke(
      'j35',
      'Casa y vecinos',
      'El vecino puso un letrero de «Silencio» junto a su fuente de agua.',
      'La fuente lo respetó a su manera. Empezó a conversar en chorritos.'),
  Joke(
      'j36',
      'Casa y vecinos',
      'La cuchara no aparecía y miré hasta debajo de la mesa.',
      'Estaba en el cajón de los tenedores, probando con quién combinaba mejor.'),
  Joke(
      'j37',
      'Casa y vecinos',
      'El reloj de la cocina y el del pasillo marcaban horas distintas.',
      'El del pasillo dijo que tenía tiempo de sobra para llegar al comedor.'),
  Joke(
      'j38',
      'Casa y vecinos',
      'La vecina le puso nombre a todas las macetas, menos a una.',
      'Es que esa todavía estaba echando raíces en el barrio.'),
  Joke(
      'j39',
      'Casa y vecinos',
      'Se abrió la ventana y la cortina empezó a bailar.',
      'Le conté que la brisa era invitada, pero quiso ofrecerle un segundo baile.'),
  Joke(
      'j40',
      'Casa y vecinos',
      'El espejo del pasillo dijo que por fin se tomaría la tarde libre.',
      'A los cinco minutos ya estaba reflejando sobre su decisión.'),
  Joke(
      'j41',
      'Tecnología con humor',
      'Mi teléfono me preguntó si quería activar el modo avión.',
      'Le dije que sí, pero que la alarma guardara mi asiento junto a la ventana.'),
  Joke(
      'j42',
      'Tecnología con humor',
      'La tableta me dijo que tenía la pantalla activa toda la tarde.',
      'Le ofrecí un té. Me pidió el descanso sin azúcar y con menos brillo.'),
  Joke(
      'j43',
      'Tecnología con humor',
      'Quise ordenar el cajón de cables por tamaño. El cargador se apuntó para hablar primero.',
      'Dijo que todo le quedaba grande, menos su trabajo de llevar corriente.'),
  Joke(
      'j44',
      'Tecnología con humor',
      'Compré un mouse silencioso y lo dejé junto a una foto de queso.',
      'Se portó tan bien que ni siquiera hizo clic en la foto.'),
  Joke(
      'j45',
      'Tecnología con humor',
      'El teclado se anotó en un taller de escritura creativa.',
      'Pidió empezar por algo breve. Una tecla ya le parecía un personaje.'),
  Joke(
      'j46',
      'Tecnología con humor',
      'La aplicación me prometió ordenar mis fotos por lugares.',
      'Puso todos mis almuerzos en un mapa: quedaban doblando por el tenedor.'),
  Joke(
      'j47',
      'Tecnología con humor',
      'Le regalé a mi planta un reloj inteligente.',
      'Solo revisa una función: la hora en que me acuerdo de regarla.'),
  Joke(
      'j48',
      'Tecnología con humor',
      'La impresora pidió elegir dónde trabajar en casa.',
      'Quería un rincón con buenas vistas y suficiente papel para dibujarlas.'),
  Joke(
      'j49',
      'Tecnología con humor',
      'Mi reloj me felicitó por levantarse temprano. Yo seguía en la cama.',
      'Tenía razón. Él llevaba una hora haciendo rondas por su esfera.'),
  Joke(
      'j50',
      'Tecnología con humor',
      'El control remoto abrió una escuela de baile para botones.',
      'El botón de pausa fue el único que dominó la parte de quedarse quieto.'),
  Joke(
      'j51',
      'Viajes',
      'Llegué a la costa con una maleta tan liviana que pensé que estaba vacía.',
      'Adentro traía aire de la casa para comparar con la brisa marina.'),
  Joke(
      'j52',
      'Viajes',
      'Le pedí a la brújula que me recomendara un buen lugar para merendar.',
      'Me dio el norte, pero la mermelada la tuve que buscar yo.'),
  Joke(
      'j53',
      'Viajes',
      'El tren anunció que saldría en cinco minutos. Mi sombrero se quedó en el banco.',
      'Quería saber cómo se sentía esperar el tren sin cabeza que lo apurara.'),
  Joke(
      'j54',
      'Viajes',
      'La mochila se quejó cuando le metí el mapa del paseo por el cerro.',
      'Decía que con lo que llevaba encima ya se sentía montaña.'),
  Joke(
      'j55',
      'Viajes',
      'Una postal tardó tanto en llegar que me llamó la atención.',
      'Hizo todo el paseo otra vez para encontrar el mejor sello.'),
  Joke(
      'j56',
      'Viajes',
      'En el bus mi sobrino buscó un asiento con espacio para las piernas.',
      'Al llegar al mar eligió una roca con vista y espacio para los cangrejos.'),
  Joke(
      'j57',
      'Viajes',
      'La maleta encontró una arena en su bolsillo después de las vacaciones.',
      'Pidió pasaje de vuelta. Era la única de las dos que sabía volver a la playa sin mapa.'),
  Joke(
      'j58',
      'Viajes',
      'Subí al mirador y saqué la cámara para guardar la vista.',
      'Desde entonces no me alcanza la memoria para tanta cordillera.'),
  Joke(
      'j59',
      'Viajes',
      'El faro pidió una semana de vacaciones en una ciudad grande.',
      'Quería ver cómo descansan las luces cuando se turnan en los semáforos.'),
  Joke(
      'j60',
      'Viajes',
      'La guía turística le preguntó al mapa si quería doblar en la próxima esquina.',
      'Contestó que prefería quedarse desplegado hasta terminar el recorrido.'),
  Joke(
      'j61',
      'Adivinanzas graciosas',
      '¿Por qué el mantel se ganó un aplauso en la casa?',
      'Porque sostuvo toda la sobremesa sin interrumpir a nadie.'),
  Joke(
      'j62',
      'Adivinanzas graciosas',
      '¿Qué lleva una nube cuando la invitan a conocer el mar?',
      'Un poco de cielo de regalo y permiso para hacer sombra.'),
  Joke(
      'j63',
      'Adivinanzas graciosas',
      '¿Por qué el zapato fue al teatro con el cordón suelto?',
      'Quería que lo dejaran saltar cuando tocaran su canción.'),
  Joke(
      'j64',
      'Adivinanzas graciosas',
      '¿Qué pidió el calendario cuando le regalaron una agenda?',
      'Un día para probar eso de tener el tiempo en el bolsillo.'),
  Joke(
      'j65',
      'Adivinanzas graciosas',
      '¿Por qué el escobillón ensayaba frente a la puerta del patio?',
      'Tenía una gira de extremo a extremo y quería barrer con la competencia.'),
  Joke(
      'j66',
      'Adivinanzas graciosas',
      '¿Cuál fue el primer negocio de la sombra de un quitasol?',
      'Dar alojamiento por horas sin cobrar la vista al mar.'),
  Joke(
      'j67',
      'Adivinanzas graciosas',
      '¿Por qué el timbre del recreo se juntó con una campanita?',
      'Quería aprender a dar buenas noticias con menos susto.'),
  Joke(
      'j68',
      'Adivinanzas graciosas',
      '¿Qué estudió el sujetador de ropa antes de trabajar en el tendedero?',
      'Cómo agarrar confianza con el viento.'),
  Joke(
      'j69',
      'Adivinanzas graciosas',
      '¿Quién se encarga de cerrar la función en el estuche de lápices?',
      'El cierre. Le gusta hacer la última entrada de punta a punta.'),
  Joke(
      'j70',
      'Adivinanzas graciosas',
      '¿Por qué una frazada pidió sitio junto a la ventana?',
      'Porque quería cumplir su sueño de arropar el amanecer.'),
  Joke(
      'j71',
      'Jardín y naturaleza',
      'El girasol se inscribió en clases de fotografía.',
      'Quería aprender a mirar algo que no fuera siempre el foco principal.'),
  Joke(
      'j72',
      'Jardín y naturaleza',
      'Un río propuso organizar una reunión de vecinos junto a la orilla.',
      'Prometió fluir con todas las opiniones, incluso las que fueran contra la corriente.'),
  Joke(
      'j73',
      'Jardín y naturaleza',
      'La menta llegó a la feria con un cartel de «Ideas frescas».',
      'Ofrecía conversaciones que terminaban en infusión.'),
  Joke(
      'j74',
      'Jardín y naturaleza',
      'El árbol estaba orgulloso de su primera actuación de primavera.',
      'Las hojas entraron a tiempo y el viento pidió otra función.'),
  Joke(
      'j75',
      'Jardín y naturaleza',
      'Un puñado de tierra quiso viajar y pidió consejo en el jardín.',
      'La maceta le ofreció salir de excursión, pero con todos los gastos de riego incluidos.'),
  Joke(
      'j76',
      'Jardín y naturaleza',
      'Le pregunté al rocío por qué se iba tan temprano de las hojas.',
      'Tenía una reserva al sol y quería desocupar la mesa de la terraza.'),
  Joke(
      'j77',
      'Jardín y naturaleza',
      'Mi suculenta pidió que la mudara a un rincón con mucha luz.',
      'Aceptó compartir departamento con el cactus si respetaban sus espacios.'),
  Joke(
      'j78',
      'Jardín y naturaleza',
      'Una piedra se quedó quieta toda la tarde mirando el arroyo.',
      'Dijo que por fin había encontrado una radio que no repetía las canciones.'),
  Joke(
      'j79',
      'Jardín y naturaleza',
      'El huerto invitó a las zanahorias a posar para una foto.',
      'Llegaron bien peinadas de hojas, pero pidieron que la foto fuera de la cintura para arriba.'),
  Joke(
      'j80',
      'Jardín y naturaleza',
      'La brisa le pidió prestado un sonido al sauce del patio.',
      'Le devolvió un susurro y se quedó con el aplauso de las ramas.'),
];
