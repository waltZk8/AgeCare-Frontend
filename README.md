# AgeCare para teléfonos

App Flutter para organizar el cuidado de una persona mayor. Familiares, cuidadores y médicos acceden a sus círculos según su cuenta y sus permisos. La persona mayor puede usar un acceso asistido por QR o código.

## Disponible en main

- Acceso y registro, confirmación y recuperación por código, invitaciones y gestión de fichas y miembros según el rol.
- Inicio del círculo, chat de texto y adjuntos, fotos, agenda de actividades, bitácora clínica y medicamentos con consulta o registro de tomas según el permiso. La bitácora permite filtrar controles, exámenes, indicaciones y notas, con autoría y adjuntos privados; se habilita cuando el servidor anuncia `clinical_log: true`.
- Avisos del teléfono en Android (FCM) con activación explícita, pedido «Necesito ayuda» con alarma local y aviso al círculo, y recordatorios de actividades y controles, además de tomas para el perfil que puede registrarlas. El pedido de ayuda no es un servicio de emergencias.
- Bandeja de avisos dentro de la app, noticias, juegos y chistes para el adulto mayor, consultas entre familias y cuidadores y asistente sujeto a la configuración del servidor.
- Vista de lecturas y simulación identificada como tal. La integración con una pulsera real requiere validación con el proveedor y el teléfono.

Flutter y Dart, Riverpod para estado, GoRouter para navegación, Dio para la API y almacenamiento seguro para los tokens de sesión.

| Ruta | Contenido |
| --- | --- |
| [lib/](lib/) | Funciones de la app, navegación y cliente de la API |
| [android/](android/) y [ios/](ios/) | Proyectos nativos |
| [assets/](assets/) | Recursos de la app |
| [test/](test/) y [integration_test/](integration_test/) | Pruebas automatizadas |
| [docs/](docs/README.md) | Guías de arquitectura, configuración y verificación |

## Ejecución local en Android

Instala Flutter y el SDK de Android. Inicia la API local con datos ficticios en el puerto 8000 y abre un emulador de Android Studio. Desde la raíz del frontend, ejecuta en PowerShell:

```powershell
$env:API_BASE_URL = 'http://10.0.2.2:8000'
flutter pub get
flutter devices
flutter run --debug "--dart-define=API_BASE_URL=$env:API_BASE_URL"
```

La app añade `/api/v1`. Si omites `API_BASE_URL` en una compilación normal, la app apunta a la API publicada en Render (el servidor de la app). `MOBILE_QA` tiene un origen local predeterminado en otro puerto, así que fija el origen explícito para usar esta receta.

En debug, Android permite HTTP solo hacia `10.0.2.2` y `localhost`. Para un teléfono de desarrollo conectado por USB, habilita la depuración USB y reenvía el puerto local antes de ejecutar la app:

```powershell
adb -d reverse tcp:8000 tcp:8000
$env:API_BASE_URL = 'http://localhost:8000'
flutter devices
$phoneId = Read-Host 'Identificador del teléfono que muestra flutter devices'
flutter run --debug -d "$phoneId" "--dart-define=API_BASE_URL=$env:API_BASE_URL"
```

Usa el identificador que muestra `flutter devices`. La [guía de prueba local](docs/modulos/prueba_local.md) explica cómo levantar el backend con datos ficticios.

`MOBILE_QA` identifica las compilaciones de QA y `MOBILE_API_EXTENSIONS` controla el resumen y la recuperación de cuenta. `USE_WEARABLE_SIMULATOR` permite la opción de simulación cuando el servidor la autoriza. `SPIKE_APP_ID` corresponde a la integración con Spike.

## Pruebas y APK

Tras resolver las dependencias:

```powershell
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug "--dart-define=API_BASE_URL=$env:API_BASE_URL"
```

El identificador Android por defecto es `cl.agecare.app` y la variante de QA usa `cl.agecare.app.qa`. Una instalación con el identificador anterior (`com.example.agecare_frontend`) queda como una app aparte. Para distribución, Gradle exige `AGECARE_ANDROID_APPLICATION_ID`, `AGECARE_KEYSTORE_PATH`, `AGECARE_KEYSTORE_PASSWORD`, `AGECARE_KEY_ALIAS`, `AGECARE_KEY_PASSWORD` y un origen HTTPS explícito en `API_BASE_URL`. El build de distribución rechaza `MOBILE_QA` y `USE_MOCKS` habilitados.

```powershell
flutter build apk --release "--dart-define=API_BASE_URL=$env:API_BASE_URL"
```

## Avisos y recordatorios

Firebase se habilita si `android/app/google-services.json` está disponible localmente y contiene un cliente para el identificador del build; el archivo no está en el repositorio y sin él la app compila y funciona sin avisos remotos. La API necesita su configuración `FCM_SERVICE_ACCOUNT_JSON` para enviar.

Los recordatorios se programan al abrir la app o tras un cambio hecho en el mismo teléfono. El aviso de actividades es una notificación de un solo sonido y la hora exacta requiere permiso.

Quedan pendientes la prueba en teléfonos físicos, la entrega real de avisos y la validación de iOS. La alarma de ayuda y los avisos se implementaron para Android.

[Documentación móvil](docs/README.md) · [Repositorio del backend](https://github.com/waltZk8/AgeCare-Backend)
