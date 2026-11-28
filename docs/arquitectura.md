# Arquitectura de la app móvil

Flutter presenta la interfaz. GoRouter define las rutas, Riverpod coordina el estado y Dio consume la API v1. El cliente guarda los tokens en almacenamiento seguro. Las funciones se organizan en [lib/features/](../lib/features/) y los servicios compartidos en [lib/core/](../lib/core/).

```mermaid
flowchart LR
    A[Pantallas Flutter] --> B[Estado y repositorios]
    B --> C[Cliente Dio]
    C --> D[API AgeCare]
    B --> E[Almacenamiento seguro]
```

La [configuración de la app](../lib/core/config/app_config.dart) añade el prefijo de versión al origen del servidor. La API vuelve a comprobar el acceso al destino, incluso al abrir un elemento de la bandeja. La app usa proyectos nativos [Android](../android/) e [iOS](../ios/). Las plataformas de escritorio conservadas por Flutter se describen como estructura del código.

El [README](../README.md) separa las funciones de `main` de la Fase 2 en revisión.
