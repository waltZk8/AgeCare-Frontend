# Compilar AgeCare para iOS sin firma

En GitHub Actions, abre **iOS sin firmar → Run workflow**. Solo se ejecuta a
pedido. Comprueba antes los minutos macOS disponibles para el repositorio
privado. El trabajo usa macOS 26, su Xcode estable y Flutter 3.47.9.
**api_base_url** equivale a **--dart-define=API_BASE_URL** de Android. Acepta el
origen HTTPS sin /api/v1. Vacío usa el backend publicado de AppConfig.
Usa un servidor de pruebas autorizado para la primera instalación.

El artefacto **AgeCare-sin-firmar** contiene **AgeCare-sin-firmar.ipa** con
Payload/Runner.app y vence a los cinco días. Es para dispositivo arm64,
requiere iOS 15.5 o posterior y **aún necesita firma**. Para comprobar si la
compilación funciona hay que ejecutar el flujo y conservar su resultado.

## Instalar para pruebas con un Apple ID gratuito

1. En un Mac con Xcode, resuelve el lock con **flutter pub get --enforce-lockfile**
   y ejecuta **flutter build ios --release --no-codesign --no-pub** para
   preparar el workspace y resolver los plugins.
2. Abre **ios/Runner.xcworkspace**, agrega tu Apple ID y selecciona
   tu **Personal Team** en Signing & Capabilities con firma automática.
   Si Apple no permite registrar cl.agecare.app con ese equipo, usa
   temporalmente un identificador propio para esa copia de prueba.
3. Solo en esa copia local quita HealthKit de la configuración de firma
   del target Runner (capacidad y CODE_SIGN_ENTITLEMENTS para la
   configuración usada). El proyecto compartido conserva HealthKit.
   Usa la app sin conectar el reloj ni habilitar push. HealthKit necesita
   un equipo con la capacidad de aprovisionamiento de pago.
4. Conecta un iPhone o iPad de prueba, activa el modo desarrollador si el
   sistema lo pide y ejecuta Runner desde Xcode. El perfil Personal Team
   tiene vigencia limitada. Vuelve a firmar cuando venza.

## Límites

- Los avisos push de esta app son Android. iOS no inicializa Firebase ni
  registra token de push sin GoogleService-Info.plist. Las alarmas y el
  trabajo Android de fondo quedan detrás del guard de plataforma.
- El SDK Spike solicita lectura de Salud. Se conserva la descripción de
  lectura y el entitlement. No se agrega permiso de escritura de datos
  de salud. Cámara, micrófono, fotos y reconocimiento tienen descripción.
  El dictado privado usa su puente Android. En iOS se conserva escritura.
- Flutter integra Swift Package Manager y usa CocoaPods para plugins que
  solo tienen podspec (Spike). ML Kit requiere iOS 15.5 y 64 bits.
  La compilación para dispositivo conserva arm64.
- Verificar en el primer flujo y después en dispositivo: arranque sin
  Firebase, sesión, QR, fotos, OCR, avisos disponibles y permisos denegados.
  El IPA sin firmar no acredita firma, instalación ni prueba iOS.
