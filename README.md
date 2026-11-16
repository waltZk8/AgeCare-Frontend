# AgeCare móvil

Aplicación Flutter para coordinar círculos de cuidado con perfiles Familiar, Cuidador, Médico y Adulto mayor.

- `lib/` contiene las pantallas, las funcionalidades y el cliente HTTP.
- `android/` e `ios/` conservan la configuración de cada plataforma.
- `assets/mobile/` contiene los recursos que usa Flutter.
- `test/` e `integration_test/` contienen las pruebas.
- La API se mantiene en [AgeCare-Backend](https://github.com/waltZk8/AgeCare-Backend).

Ejecuta `flutter pub get`, `flutter analyze` y `flutter test` desde la raíz. Consulta el [manual técnico](docs/continuidad-20261106/MANUAL_TECNICO.md) para los parámetros de compilación. Los documentos de continuidad contienen referencias históricas.

## Retiro del prototipo

1. Validar registro, reenvío y aceptación con códigos en la APK instalada.
2. Activar MOBILE_ONLY_ONBOARDING en el backend después de validar en pruebas. La configuración permite volver al comportamiento anterior.
3. Verificar correo real y compatibilidad con enlaces anteriores al pegarlos en la APK. Revisar dependencias externas y dejar transcurrir hasta siete días desde el último correo con enlace, o gestionar su reemisión.
4. Integrar esta rama y retirar el despliegue del prototipo cuando se cumplan los puntos anteriores.
