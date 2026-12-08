# AgeCare · visual, vitrina e iOS · 08/12/2026

1. **Apariencia.** Tonos por sección, encabezado común y superficies con
   borde y velo. Cuidadoras, asistente y noticias tienen tonos propios.
   El velo se vuelve opaco, con borde marcado, en alto contraste. Solo
   la barra inferior usa desenfoque. Se mantienen los estados clínicos,
   la tipografía, los textos de controles, sus claves y las rutas.
2. **Agilidad.** El catálogo y las noticias construían toda la página
   cargada. Ahora sus listas construyen los elementos al entrar al
   viewport. Los avatares se decodifican al ancho físico necesario
   y su caché se retira al sustituir la foto o cerrar la vista. La
   recuperación de fotos ya no espera antes del primer cuadro. Los
   nuevos selectores esperan la recuperación para conservar el destino.
   Editar un campo actualiza su progreso y vista previa sin reconstruir
   todo el catálogo en cada tecla. Las transiciones duran 160–220 ms
   y se omiten si el sistema pide reducir movimiento. Sin mediciones de tiempo.
3. **Cuidadoras.** Avatar mayor, datos con iconos, etiquetas solo para
   servicios separados, información autodeclarada y contacto fijo en
   la ficha. Reseñas y reporte se mantienen accesibles. Mi perfil agrupa
   campos con ayudas y muestra progreso y vista previa con la tarjeta
   del catálogo. La búsqueda sigue a cargo del servidor paginado.
4. **Noticias.** El filtro muestra categorías de lo cargado, ofrece
   Ciencia y explica cuando no hay coincidencias. Las etiquetas tienen
   tono por categoría. La reproducción conserva el orden del feed.
5. **iOS.** Flujo manual con Flutter 3.47.9, macOS 26, 40 min, solo
   lectura, API configurable y artefacto de cinco días. Targets de
   Runner y RunnerTests y mínimo común de iOS 15.5. SwiftPM con
   CocoaPods para Spike. Se conserva HealthKit de lectura. Los guards
   existentes dejan alarmas, tareas de fondo y push Android fuera de
   iOS, y la configuración desactiva el arranque automático de FCM.
   Ver [instalación con Apple ID gratuito](ios-sin-firma.md).

**Verificación real.** Dart analyze terminó sin observaciones. YAML,
plists, HealthKit y targets se validaron estáticamente. El lock coincide
con la referencia de publicación. Se agregaron casos de temas y contraste,
vitrina a 360×640/200 %, progreso, vista previa y filtro de noticias.
Los intentos de Flutter analyze --no-pub y Flutter test --no-pub no
iniciaron el análisis ni la suite. El entorno no puede acceder al
lockfile del SDK y el intento directo de test también quedó bloqueado
por libimobiledevice.stamp. La revisión de Dart permitió corregir una
constante inválida de noticias, el import de transiciones iOS y avisos
de estilo. Quedan por ejecutar las pruebas de widgets, el flujo iOS y
las comprobaciones nativas en teléfono.

**Archivos.** lib/main.dart y lib/core/theme/{app_colors,app_theme,section_widgets}.dart.
En lib/features: encabezados en shell/dashboard_screen, patients/{elder_home,
patient_workspace_screen}, routine/routine_panel, medications/medications_panel,
vitals/vitals_panel, controls/controls_panel, photos/photos_panel, settings/more_screen,
chat/chat_panel, assistant/assistant_screen y entertainment/entertainment. También
photos/photo_recovery, marketplace/{market_screen,market_visuals,professional_photo}
y news/{news_screen,news_view,news_image}. Pruebas en test/{section_presentation,
market_polish,news_screen}_test.dart. iOS: .github/workflows/ios.yml,
ios/Podfile, ios/Runner/Info.plist, ios/Runner.xcodeproj/project.pbxproj,
ios/Flutter/{AppFrameworkInfo.plist,Debug.xcconfig,Release.xcconfig} y
docs/ios-sin-firma.md. Todo dentro de codigo/frontend.

Referencias: [Flutter y SwiftPM](https://docs.flutter.dev/packages-and-plugins/swift-package-manager/for-app-developers),
[imagen macOS 26](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md),
[mínimo de ML Kit](https://developers.google.com/ml-kit/migration/ios)
y [capacidad HealthKit](https://developer.apple.com/documentation/xcode/configuring-healthkit-access).
