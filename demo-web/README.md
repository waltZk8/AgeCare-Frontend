# AgeCare · Web

Esta carpeta es la raíz de despliegue de Vercel. La documentación del repositorio se concentra en [docs](../docs/README.md).

## Dos recorridos distintos

- **`/conectado`**: aplicación publicada con registro/login, API FastAPI, persistencia en PostgreSQL y permisos de servidor. La raíz del sitio redirige a esta ruta.
- **`/presentacion`**: prototipo de referencia con identidades y datos locales simulados. Sus credenciales públicas no funcionan en la aplicación conectada.

La web conectada incorpora chat, fotos, controles, marketplace y rutina. [Estado y pendientes](../docs/estado-y-plan.md).

## Desarrollo y pruebas

[Guía de la web conectada](../docs/web-conectada.md), [despliegue Vercel](../docs/despliegue-vercel.md) y [pruebas](../docs/pruebas-y-evidencia.md).

`INICIAR_MVP.bat` y abrir `index.html` sirven al prototipo local. Un servidor estático de Python no reproduce el proxy `/api/v1` de Vercel ni basta para probar la aplicación conectada.

Las instrucciones y cuentas del prototipo se conservan como [antecedente del 11/10](../docs/historico/prototipo-local-20261011.md). No utilizar datos reales de salud durante el piloto.
