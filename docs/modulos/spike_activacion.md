# Activar el reloj en AgeCare

Las claves habilitan el servidor. Para conectar el primer reloj desde la app también hace falta distribuir la versión con el conector móvil de Spike validado. Mientras la app use el conector predeterminado, el botón de vinculación seguirá inactivo. Realiza primero estas comprobaciones en un entorno de prueba, con una ficha ficticia y un dispositivo autorizado.

| Orden | Dónde se hace | Campo o acción | Qué poner o comprobar |
|---|---|---|---|
| 1 | Render → agecare-backend-vhog → Environment | SPIKE_ENABLED | Dejar vacío al preparar el servicio. Pedir al equipo que confirme que aplicó la migración de base de datos y que DB_ECHO está en false. |

| 2 | Render → agecare-backend-vhog → Environment | SPIKE_APP_ID | Identificador numérico de la aplicación de Spike. |
| 3 | Render → agecare-backend-vhog → Environment | SPIKE_API_KEY | Clave de API de esa aplicación, de al menos 16 caracteres. |
| 4 | Render → agecare-backend-vhog → Environment | SPIKE_API_BASE_URL | Base HTTPS confirmada para la cuenta. Ejemplo `https://app-api.spikeapi.com/v3`. |
| 5 | Render → agecare-backend-vhog → Environment | CONSENT_POLICY_VERSION | Identificador exacto de la versión aprobada por la empresa. Sin él, el servidor puede arrancar pero la persona mayor no puede autorizar el reloj. |
| 6 | Render → agecare-backend-vhog → Environment | SPIKE_ENABLED | Por último, escribir `true`, guardar y aplicar mediante un nuevo despliegue. Esperar a que Render lo marque activo. El servidor rechaza el arranque si faltan credenciales requeridas, la URL es inválida o el registro SQL está activado. |

## Tres comprobaciones con la cuenta y la app habilitadas

El webhook es opcional. La vinculación y la carga por consulta solo requieren las variables de la tabla.

1. **Autorizar y vincular.** Entrar como persona mayor, abrir Inicio → «Reloj inteligente», autorizar y vincular el dispositivo de prueba. Al finalizar la carga, la app consulta Spike y confirma la vinculación si ya aparece un proveedor habilitado.
2. **Comprobar una lectura.** Generar una medición identificable por hora en el dispositivo autorizado. Pulsar «Sincronizar lecturas» y comprobar el número de lecturas nuevas. Si Spike todavía está procesando los datos, esperar unos minutos y repetir. Verificar que la ficha recibió la lectura de origen wearable y que no se duplica al volver a consultar.
3. **Revocar.** Pulsar «Revocar consentimiento» y actualizar. Debe aparecer «Vinculación revocada». Generar otra medición y verificar con el equipo que no se incorporó a la ficha. Las lecturas anteriores se conservan.

## Datos de prueba para sueño y oxígeno en Health Connect Toolbox

Usa una ficha ficticia con el reloj vinculado. Desde Inicio, en «Reloj inteligente», acepta «Autorizar sueño y oxígeno». En Health Connect, permite a Toolbox escribir esos dos tipos y a AgeCare leerlos.

| Registro | Campos y valores de prueba |
|---|---|
| **Sleep session** | Desde ayer a las **23:00** hasta hoy a las **07:00**, en la hora local del teléfono. Si Toolbox permite cargar fases, ingresa **Ligero 23:00–01:00**, **Profundo 01:00–02:30**, **Ligero 02:30–05:00**, **REM 05:00–06:30** y **Despierto 06:30–07:00**. La sesión dura 8 h e incluye 30 min despierto. |
| **Oxygen saturation** | Hoy a las **06:50**, valor **97 %**. Es un registro puntual separado. |

El fin del sueño y la muestra de oxígeno deben quedar después de la vinculación y del consentimiento base. Si vinculaste hoy después de las horas de ejemplo, usa un fin de sueño pasado que sea posterior a la vinculación, retrocede ocho horas para el inicio y desplaza las fases en bloque. Coloca el oxígeno al instante de término o inmediatamente después, siempre en el pasado. Después toca «Sincronizar lecturas» y vuelve a consultar si Spike aún está procesando los datos. Una sesión sin fases informadas muestra su duración, mientras que la barra requiere fases.

[Toolbox de Android](https://github.com/android/health-samples/blob/main/health-connect/HealthConnectSample/README.md#health-connect-toolbox) · [Registro de sueño](https://developer.android.com/health-and-fitness/health-connect/experiences/sleep) · [Registro de saturación de oxígeno](https://developer.android.com/reference/kotlin/androidx/health/connect/client/records/OxygenSaturationRecord)

## Apagado inmediato

En Render → agecare-backend-vhog → Environment, vaciar `SPIKE_ENABLED`, guardar y aplicar el despliegue. El corte surte efecto cuando la nueva versión queda activa. Actualizar la tarjeta y comprobar «Próximamente». El apagado corta las rutas de AgeCare. Verificar por separado la desconexión remota en Spike.

## Pendiente de validación real

Confirma con Spike la configuración de Android para el identificador de
distribución `cl.agecare.app` y su firma. QA usa `cl.agecare.app.qa`.
Confirmar que la cuenta emite un JWT compatible con el SDK con vigencia máxima de 15 minutos, que el reloj corresponde a la persona cuidada y que la cuenta permite consultar el proveedor integrado, el pulso y los pasos. Medir la demora y comprobar unidades, duplicados, permisos del sistema y revocación remota. Registrar resultados sin copiar claves, tokens ni datos de salud en los logs.
