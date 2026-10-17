# Arquitectura del frontend

## Web publicada

HTML, CSS y módulos JavaScript ES en [demo-web/conectado](../demo-web/conectado). Vercel sirve los recursos y reenvía `/api/v1/*` al backend de Render mediante [vercel.json](../demo-web/vercel.json).

```mermaid
flowchart LR
    U[Teléfono o tablet] --> W[Web adaptable · HTML / CSS / JavaScript]
    W --> V[Vercel · proxy /api/v1]
    V --> A[FastAPI · Render]
    A --> D[(PostgreSQL · Neon)]
    A --> B[Brevo · correo]
    A --> N[NVIDIA · asistente contextual]
```

El cliente usa `ApiClient`, con token en memoria, cancelación de solicitudes y respuestas privadas sin caché. El servidor comprueba permisos; ocultar botones no es autorización. Las claves de Brevo, NVIDIA y de la base permanecen en el backend.

La voz utiliza `speechSynthesis` y una voz local compatible en español, tras una acción del usuario. Los juegos son locales y no producen evaluación clínica. Las preferencias de texto/tema se guardan localmente; los registros compartidos de la aplicación conectada se guardan en servidor.

## Diseño para móvil y tablet

Navegación inferior o menú de secciones, texto ajustable, tema claro/oscuro y composición por perfil. El objetivo de entrega es una aplicación utilizable desde teléfono/tablet y posteriormente Android. La revisión en Chromium con tamaños adaptables no acredita ejecución en dispositivos físicos ni en WebView.

## Base Flutter independiente

[lib](../lib) mantiene Dart/Flutter, Riverpod, GoRouter, Dio y flutter_secure_storage según [pubspec.yaml](../pubspec.yaml). Es una base anterior con cobertura de acceso/fichas incompleta: la pantalla Flutter de login sigue siendo un marcador aunque el endpoint del backend ya exista.

Las carpetas `android`, `ios`, `web`, `linux`, `macos` y `windows` son proyectos de plataforma del árbol Flutter. Su existencia no acredita aplicaciones compiladas ni cambia el objetivo de teléfono/tablet. No se elimina ese código por motivos de presentación.

La API real usa Python/FastAPI, SQLAlchemy/asyncpg y PostgreSQL/Neon; la infraestructura desplegada es Vercel + Render + Neon. Azure pertenece al diseño histórico, no a esta implementación en la nube.

## Límites actuales

No hay APK validada, push, grabación de audio del chat ni plan farmacológico conectado. Pulsera y el Docker completo de API/base permanecen en ramas de borrador. Consultar el [estado](estado-y-plan.md) antes de atribuir capacidades a la aplicación publicada.
