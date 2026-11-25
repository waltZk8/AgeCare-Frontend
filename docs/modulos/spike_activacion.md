# Activar el reloj en AgeCare

Las claves habilitan el servidor. Para conectar el primer reloj desde la app también hace falta distribuir la versión con el conector móvil de Spike validado. Mientras la app use el conector predeterminado, el botón de vinculación seguirá inactivo. Realiza primero estas comprobaciones en un entorno de prueba, con una ficha ficticia y un dispositivo autorizado.

| Orden | Dónde se hace | Campo o acción | Qué poner o comprobar |
|---|---|---|---|
| 1 | Render → agecare-backend-vhog → Environment | SPIKE_ENABLED | Dejar vacío al preparar el servicio. Pedir al equipo que confirme que aplicó la migración de base de datos y que DB_ECHO está en false. |
| 2 | Panel de Spike → aplicación correspondiente → configuración de webhook | Main Webhook URL | Guardar `https://agecare-backend-vhog.onrender.com/api/v1/integrations/spike/webhook`. Copiar la Webhook Signature Key de esa aplicación para el paso 5. |
| 3 | Render → agecare-backend-vhog → Environment | SPIKE_APP_ID | Identificador numérico de la aplicación de Spike. |
| 4 | Render → agecare-backend-vhog → Environment | SPIKE_API_KEY | Clave de API de esa aplicación, de al menos 16 caracteres. |
| 5 | Render → agecare-backend-vhog → Environment | SPIKE_WEBHOOK_SECRET | Webhook Signature Key del paso 2, de al menos 32 caracteres. |
| 6 | Render → agecare-backend-vhog → Environment | SPIKE_API_BASE_URL | Base HTTPS confirmada para la cuenta. Ejemplo `https://app-api.spikeapi.com/v3`. |
| 7 | Render → agecare-backend-vhog → Environment | CONSENT_POLICY_VERSION | Identificador exacto de la versión aprobada por la empresa. Sin él, el servidor puede arrancar pero el familiar no puede autorizar el reloj. |
| 8 | Render → agecare-backend-vhog → Environment | SPIKE_ENABLED | Por último, escribir `true`, guardar y aplicar mediante un nuevo despliegue. Esperar a que Render lo marque activo. El servidor rechaza el arranque si faltan credenciales requeridas, la URL es inválida o el registro SQL está activado. |

## Tres comprobaciones con la cuenta y la app habilitadas

1. **Autorizar y vincular.** Entrar como familiar propietario, abrir «Conectar reloj», autorizar, comprobar la versión y vincular el dispositivo de prueba. Actualizar el estado. Debe pasar de pendiente a conectado una vez que Spike entregue el aviso firmado. Si queda pendiente, revisar la entrega del webhook en el panel de Spike.
2. **Comprobar una lectura.** Generar una medición identificable por hora en el dispositivo autorizado. Confirmar la entrega del aviso en Spike. Pedir al equipo que compruebe que la ficha de prueba recibió una lectura de origen wearable con hora, unidad y valor esperados y que reenviar el mismo aviso no la duplica. El panel del simulador no acredita esta prueba.
3. **Revocar.** Pulsar «Revocar consentimiento» y actualizar. Debe aparecer «Vinculación revocada». Generar otra medición y verificar con el equipo que no se incorporó a la ficha. Las lecturas anteriores se conservan.

## Apagado inmediato

En Render → agecare-backend-vhog → Environment, vaciar `SPIKE_ENABLED`, guardar y aplicar el despliegue. El corte surte efecto cuando la nueva versión queda activa. Actualizar la tarjeta y comprobar «Próximamente». El apagado corta las rutas de AgeCare. Verificar por separado la desconexión remota en Spike.

## Pendiente de validación real

Confirma con Spike la configuración de Android para el identificador de
distribución `cl.agecare.app` y su firma. QA usa `cl.agecare.app.qa`.

Confirmar que la cuenta emite un JWT compatible con el SDK con vigencia máxima de 15 minutos, que el reloj corresponde a la persona cuidada y que el proveedor entrega los eventos firmados esperados. Medir la demora y comprobar unidades, duplicados, permisos del sistema y revocación remota. Registrar resultados sin copiar claves, tokens ni datos de salud en los logs.
