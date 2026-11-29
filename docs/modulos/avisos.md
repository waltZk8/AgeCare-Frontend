# Avisos móviles y recordatorios F2

Esta nota actualiza el comportamiento y los límites de entrega de la [guía F2 del servidor](../../../backend/docs/modulos/avisos.md).

## Desactivar avisos o salir sin conexión

La app guarda de forma persistente que el token de Firebase está pendiente de borrado. Intenta borrarlo al abrir y al volver a primer plano, incluso antes de restaurar la sesión. La espera durante el cierre de sesión sigue acotada. Mientras el borrado esté pendiente, no se registra el token de forma automática. La persona puede activar los avisos de nuevo de forma explícita. La app espera a que termine cualquier borrado nativo en curso antes de registrar el token y sustituye la marca pendiente cuando el registro nuevo se confirma.

La vigencia de una hora se aplica a cada aviso ya enviado. Si el teléfono quedó registrado y la revocación de sesión tampoco llegó al servidor, pueden generarse y llegar **avisos nuevos** mientras el token y la sesión anterior sigan vigentes. La sesión puede durar hasta 30 días desde su emisión con la configuración predeterminada. Un aviso que FCM ya haya aceptado todavía puede llegar dentro de su propia vigencia.

## Recordatorios y conexión

Un HTTP 401 durante una validación conserva la preferencia y las alarmas. Si la sesión termina de forma confirmada, la app las retira al desvincular la cuenta. Los rechazos 403 o 404 quitan el acceso confirmado al círculo o a la fuente que corresponda.

Si la persona activa los recordatorios y falla la consulta, el control muestra que la preferencia quedó activada y que aún falta programarlos. La app vuelve a intentar la programación al regresar a primer plano.
