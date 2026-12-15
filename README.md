# AgeCare para teléfonos

App Flutter para organizar el cuidado de una persona mayor. Familiares, cuidadores y médicos acceden a sus círculos según su cuenta y sus permisos. La persona mayor puede usar un acceso asistido por QR o código.

## Disponible en main

- Acceso y registro, confirmación y recuperación por código, invitaciones y gestión de fichas y miembros según el rol. Cada cuenta tiene una sola sesión activa. Una cuenta Familia tiene una sola ficha activa y puede eliminarla.
- Inicio del círculo, chat de texto y adjuntos, fotos, agenda de actividades, bitácora clínica y medicamentos con consulta o registro de tomas según el permiso. La bitácora permite filtrar controles, exámenes, indicaciones y notas, con autoría y adjuntos privados; se habilita cuando el servidor anuncia `clinical_log: true`.
- Perfil médico: sin chat, con signos vitales y documentos clínicos (PDF y Word). Todos los perfiles aceptan términos y privacidad de forma obligatoria.
- Marketplace de cuidadoras con reseñas y artículos, y planes Gratis y Pro.
- Panel de signos del reloj: pulso, pasos, oxígeno y sueño. El adulto mayor ve un resumen en Inicio y una pantalla propia «Reloj inteligente», sin apartado Salud. Familiar, cuidadora y médico ven la vista detallada con color. Sueño y oxígeno requieren una autorización aparte. El asistente puede citar los resúmenes diario y semanal. El conector usa `spike_flutter_sdk` con Health Connect en Android.
- Avisos del teléfono en Android (FCM) con activación explícita, pedido «Necesito ayuda» con alarma local y aviso al círculo, y recordatorios de actividades y controles, además de tomas para el perfil que puede registrarlas. El pedido de ayuda no es un servicio de emergencias.
- Bandeja de avisos dentro de la app, noticias (incluye ciencia), juegos y chistes con voz para el adulto mayor, consultas entre familias y cuidadoras y asistente sujeto a la configuración del servidor.
- Simulación de lecturas, identificada como tal, cuando el servidor la autoriza.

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

La alarma de ayuda y los avisos se implementaron para Android. El proyecto Firebase de las pruebas es reemplazable: la empresa pone su propio `google-services.json` y la cuenta de servicio en el servidor, sin cambiar código.

## Estado y límites conocidos

- iOS: se compila sin firma con el flujo «iOS sin firmar» ([guía](docs/ios-sin-firma.md)). La versión del 09-12 se instaló y probó en un iPad con un Apple ID gratuito. Las vistas posteriores, como el panel de signos, no se probaron en iOS. No hay avisos remotos en iOS: faltan la cuenta de Apple de pago y `GoogleService-Info.plist`. La firma definitiva la crea quien reciba la app.
- Reloj: probado de punta a punta con un emulador, Health Connect Toolbox y un reloj Wear OS emulado. Falta probar un reloj físico.
- Conteo doble de pasos: si Spike entrega una muestra primero redondeada a la hora y después con la hora exacta, el servidor guarda ambas y el total de pasos del día se infla ([detalle](https://github.com/waltZk8/AgeCare-Backend/blob/main/docs/spike.md)). Queda sin corregir por decisión del cierre de la app.
- Pendientes de comprobar en equipos reales: entrega de FCM y los recorridos de aviso y alarma en teléfonos.
- Los términos y la política de privacidad son redacción propia y los debe revisar la empresa.


[Documentación móvil](docs/README.md) · [Repositorio del backend](https://github.com/waltZk8/AgeCare-Backend)
