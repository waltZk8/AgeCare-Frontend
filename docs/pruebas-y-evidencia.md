# Pruebas y evidencia de la app móvil

Desde la raíz, con dependencias resueltas:

```powershell
flutter analyze --no-pub
flutter test --no-pub
```

Las [pruebas Flutter](../test/) incluyen acceso y permisos, chat, agenda, fotos, medicación, noticias y adaptación de pantallas. Las [pruebas de integración](../integration_test/) ejercitan flujos móviles. Sus escenarios requieren objetivos y configuración de QA según el caso. La [guía del emulador](modulos/prueba_local.md) describe el backend local y su configuración.

Un análisis limpio comprueba el código Dart. Las pruebas con puertos sustituidos verifican el comportamiento de los recorridos simulados. La entrega de correo, FCM, integraciones de dispositivo y validación de iOS requieren pruebas específicas en sus entornos.
