# Uso y desarrollo de la web conectada

## Acceso y perfiles

La [web del piloto](https://agecarevercelmvp.vercel.app/conectado) comienza con Iniciar sesión / Crear cuenta. Las credenciales públicas del prototipo no corresponden a cuentas del backend.

Familia puede crear una ficha y su círculo. El responsable genera un código ligado a correo y rol; comparte ese código con el destinatario. No se envía automáticamente un correo de invitación. Para aceptar se requiere correo confirmado y código vigente, de un solo uso y para la cuenta correcta.

Un Cuidador sin membresía ve consultas, perfil, cuenta y accesibilidad. Publicar su perfil requiere correo confirmado. Aceptar disponibilidad comercial no concede acceso al círculo. Médico y Adulto mayor acceden a fichas únicamente por membresía y con sus permisos.

## Recorridos actuales

- **Salud:** ficha básica y notas, sin afirmar que sea un expediente clínico completo.
- **Rutina / Mi día:** actividades por día de Santiago, creación/edición y cumplimiento según permisos. Más → Controles mantiene fecha/notas del control, sin archivos ni recordatorios.
- **Chat:** texto del círculo, paginación y actualización periódica mientras está abierto. No graba audio ni adjunta fotos dentro de los mensajes.
- **Fotos:** galería independiente con carga por Familia y lectura privada del círculo.
- **Cuidadoras / Consultas:** catálogo voluntario y conversación privada entre Familia y el cuidador destinatario.
- **Asistente:** botón flotante y preguntas sugeridas editables; consulta los registros autorizados. No prescribe ni modifica datos.
- **Diversión / Accesibilidad:** juegos, chistes, lectura local, tema y tamaño de texto.

Datos de salud ficticios durante el piloto. La marca de actividad realizada es una declaración del usuario, no prueba de cumplimiento físico ni administración de medicamentos.

## Entorno de desarrollo

Desde la raíz del repositorio puede servirse el prototipo con `python -m http.server 8080 --directory demo-web --bind 127.0.0.1`. Ese servidor estático no reproduce el proxy de API.

Para comprobar la aplicación conectada usar un Preview de Vercel o los scripts QA con el servidor efímero local correspondiente. No ejecutar los scripts entre cuentas contra producción. Ver [pruebas](pruebas-y-evidencia.md).

## Sesión y privacidad

Token solamente en memoria; recargar requiere entrar nuevamente. Salir limpia la interfaz y cancela solicitudes; todavía no revoca el JWT en servidor. El cliente descarta respuestas tardías al cambiar cuenta/paciente. Vercel reenvía al backend sin exponer claves de proveedores.

[Despliegue en Vercel](despliegue-vercel.md) · [Marketplace](modulos/marketplace.md) · [Rutina](modulos/rutina.md).
