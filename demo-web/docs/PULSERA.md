# Pulsera: recorrido de la actividad 32

## Qué puede probarse

Requiere el incremento de backend `feat/wearable-ingesta-20261017` y su migración. No fusionar frontend antes de disponer de la API correspondiente.

1. Iniciar sesión como Familia responsable, con correo confirmado y una persona ficticia seleccionada.
2. Abrir **Más → Pulsera**, o **Salud → Consultar pulsera**.
3. Marcar que se entienden los datos ficticios y pulsar **Activar simulación**.
4. Elegir hoy o un día anterior y pulsar **Generar lecturas simuladas**.
5. Ver frecuencia cardíaca, oxígeno y pasos con fecha, unidad y rótulo de simulación. Repetir el mismo día: no duplica lecturas.
6. Entrar como otro integrante del mismo círculo: puede leer, sin habilitar ni importar. Una cuenta ajena no accede.
7. **Desactivar pulsera** oculta las lecturas y evita importaciones. Al reactivar el mismo modo se recupera su historial.

Las lecturas se almacenan en backend; no se guardan en localStorage ni se envían a la IA. La simulación se genera en AgeCare, no en Spike. Una llamada al proveedor solo se ofrece cuando el servidor la habilita explícitamente; aún requiere completar la vinculación real del dispositivo y validar el contrato del proveedor.

## Evidencia y límites

El script `scripts/qa-wearable.cjs` usa Chromium con API y SQLite efímeros reales. Comprueba generación por Familia, lectura por Adulto mayor, aislamiento de cuenta ajena, repetición sin duplicados, desactivación, limpieza al salir, móvil 390×844, tablet 1024×768 y texto 200 %. Las pruebas de Spike sustituyen HTTP: no acreditan servicio o wearable físico.

La aplicación actual es web adaptable. Docker para backend/base no sustituye el empaquetado Android; el APK sigue siendo un entregable independiente.
