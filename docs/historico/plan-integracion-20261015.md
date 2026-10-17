> **Documento histórico.** Describe una entrega anterior; sus pendientes, pruebas e instrucciones no representan el estado actual. Consultar el [índice vigente](../README.md). Los enlaces históricos apuntan a la revisión conservada.

# Plan de integración de AgeCare

Estado revisado: 15 de octubre de 2026. Este archivo describe la integración web real; `VALIDACION.md` y el README del MVP documentan también pruebas del prototipo local y no acreditan funciones del servidor. El orden siguiente es una propuesta de ejecución del incremento, no una sustitución de los requisitos de la empresa. Walter priorizó recuperar chistes/lectura, fotos compartidas, controles de fecha/notas y corregir el salto móvil antes del marketplace.

## Qué ya existe y cómo se comprobó

| Función | Estado y evidencia | Límite |
|---|---|---|
| Registro, acceso y perfiles | Implementados en API e interfaz; acceso probado por Walter y en pruebas locales. | Un perfil declarado no acredita una profesión ni da acceso a fichas ajenas. |
| Confirmación de correo | Walter comprobó recepción real por Brevo y estado confirmado. | Recuperación de contraseña pendiente. |
| Fichas básicas | Guardadas en la base; Walter comprobó persistencia al reingresar. | No equivale al expediente clínico completo. |
| Asistente IA | Consulta ficha básica y notas; hubo respuesta real comprobada por Walter. Este incremento añade hasta 20 controles por fecha, probado localmente. | No consulta medicamentos ni historial de chat; no conserva una conversación del asistente. Controles pendientes de desplegar. |
| Chat del círculo | API y texto compartido implementados; prueba local con cuatro cuentas y base efímera. En la aplicación, entrada Chat. | Falta recorrido de dos cuentas en producción con Walter. No hay audio/fotos, push ni WebSocket. |
| Juegos | Motor local reutilizado y estilos corregidos; QA local de los tres tableros. | No son una evaluación clínica ni sincronizan puntuación en el servidor. |
| Chistes y lectura en voz alta | Seis chistes, lectura de pantalla/mensajes/respuesta con voz local española. Conexión probada con síntesis sustituida. | Pendiente probar sonido en teléfono y WebView; depende de una voz local disponible. |
| Fotos familiares | Carga por Familia y consulta privada por integrantes; recorrido local entre dos cuentas con API/base reales. | Pendiente desplegar y revisar. 20 fotos/círculo, 200 globales en PostgreSQL para el piloto. |
| Controles | Fecha y notas compartidas, edición con versión y permisos de servidor; pruebas locales entre cuentas. | Sin archivos, horas ni recordatorios, según elección de Walter. Pendiente desplegar. |
| Marketplace | Implementado en rama: perfil voluntario, catálogo, consulta/respuesta privada, aceptación/descarte y reingreso. QA local de tres cuentas y seis pruebas de API. | Publicación pendiente; una consulta por pareja, sin pagos ni acreditación profesional. Ver MARKETPLACE.md. |
| Rutina compartida | Implementada en rama y probada: actividades con fecha/hora, cumplimiento, edición y permisos. | Pendiente de publicación; sin recurrencias ni recordatorios. Ver RUTINA.md. |
| Salud detallada, medicinas y alertas | Experiencia local de referencia conservada. | Pendientes de integración con permisos y persistencia del servidor. |

## Regla de trabajo

Cada módulo debe completar un recorrido de principio a fin, con permisos en servidor y prueba entre cuentas cuando corresponda, antes de considerarse integrado. Conservar diseño, logo y experiencia útil del prototipo. No copiar sus mensajes ficticios a cuentas reales ni presentar estados locales como envíos reales. Mantener el acceso inicial Iniciar sesión / Crear cuenta.

## 1. Chat visible y acceso al asistente — este incremento

- Identificar la entrada como Chat y la pantalla como Chat familiar.
- Explicar cuando el círculo solo tiene un integrante y ofrecer acceso a invitaciones al responsable.
- Mantener mensajes guardados, paginación y lectura desde cuentas distintas del mismo círculo.
- Botón flotante Asistente IA accesible desde las secciones, situado sobre la navegación móvil, con foco de teclado y oculto fuera de sesión.
- Preguntas sugeridas editables; no enviar una consulta automáticamente al tocar una sugerencia.
- Este acceso no amplía las fuentes de datos ni las capacidades clínicas del modelo.

Cierre: recorrido de cuatro cuentas en QA local, revisión a 390×844 y 1024×768, 200 % de texto y comprobación posterior del usuario en Preview/producción.

## 2. Marketplace Familia ↔ Cuidador — implementado, pendiente de publicación

Primero cerrar el incremento solicitado de fotos, fecha/notas de controles y recuperación de lectura/chistes: 53 pruebas Node, 48 Python y recorrido local entre Familia/Adulto mayor aprobados; falta despliegue del backend, Preview y comprobación del usuario. No requiere configuración nueva ni entrega APK. Después continúa este módulo de marketplace.

- Crear/editar el perfil público de Cuidador con publicación voluntaria y datos de prueba durante el piloto; conservar la composición visual del catálogo original.
- Familia consulta el catálogo y abre una consulta privada dirigida a una cuidadora específica. El mensaje aparece en la bandeja de esa cuenta y admite respuesta.
- Estados Pendiente, Respondida, Aceptada y Descartada, con transiciones validadas en servidor y persistencia al salir/reingresar.
- Separar las consultas comerciales del chat del círculo. Aceptar una consulta no incorpora automáticamente a una persona al expediente; el acceso requiere invitación del responsable.
- Sin pagos ni contratos automatizados en este incremento. La publicación del perfil no acredita habilitación profesional.

Cierre: Familia envía a Cuidadora A, A responde, Familia ve la respuesta; Cuidadora B no puede leer ni responder cambiando IDs. Aceptar/descartar conserva el estado tras recarga y no concede acceso clínico. La base y ambos clientes muestran el mismo resultado.

## 3. Rutina y calendario compartidos — incremento de actividades

- Controles simples de fecha/notas: implementados en el incremento del 15 de octubre, pendientes de publicación. Walter descartó adjuntar archivos para este recorrido.
- Actividades de rutina con fecha/hora, validación, edición y estado compartido por paciente: siguiente ampliación por acordar; no se presume incluida en los controles simples.
- Permisos por membresía, presentación de zona horaria y prevención de duplicados/reintentos.
- Añadir estas fuentes al asistente solo cuando existan endpoints y datos autorizados.

Cierre: dos cuentas autorizadas crean/consultan una actividad y ven el mismo estado; una cuenta ajena recibe rechazo del servidor. Ninguna cita escrita en notas se convierte silenciosamente en un recordatorio.

## 4. Salud detallada, medicación y avisos

- Integrar por separado mediciones, bitácora/documentos, plan farmacológico y registro de administración, con matriz de permisos acordada y trazabilidad.
- Separar la indicación médica de la administración registrada por el cuidador; definir revisión de cambios hechos por Familia.
- Añadir avisos internos y definir el alcance del SOS. Nunca afirmar que se contactan emergencias sin una integración real validada.
- Galería privada y lectura local tienen recorrido local en el incremento del 15 de octubre; quedan su publicación y comprobación en teléfono. Mensajes de audio y push requieren su propio recorrido de almacenamiento, autorización y entrega.

Cierre: criterios por módulo, auditoría y casos de acceso indebido antes de pruebas con información sensible. Definición de consentimiento y retención con la empresa pendiente; continuar con datos ficticios.

## 5. Entrega empresarial y Android

- Recuperación de contraseña, revocación de acceso/sesión y revisión de autorización; configuración y titularidad de servicios bajo administración acordada con la empresa.
- Compilar y verificar Android con backend real y sin credenciales de demostración ni claves de proveedor en el paquete.
- Validación con usuarios y dispositivos reales; los tests automáticos y las capturas no sustituyen esa evaluación.

## Evidencia y publicación

Entregar PR revisable por repositorio cuando hay dependencia API/interfaz. Walter autorizó el 15 de octubre avanzar y publicar autónomamente sin gastos. Se conserva trabajo en ramas y PR, pruebas previas y comprobación del despliegue; no editar main directamente. Antes de fusionar, indicar qué se implementó, qué se probó localmente, qué comprobó el usuario y qué queda pendiente. Después de publicar y comprobar el incremento solicitado de fotos/controles/lectura, continúa el marketplace; no retrasarlo mediante retoques visuales sin un defecto concreto.
