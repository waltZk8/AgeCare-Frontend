> Avance móvil 06/11/2026: ver [estado y límites](docs/continuidad-20261106/ESTADO_Y_ENTREGA.md), [manual técnico](docs/continuidad-20261106/MANUAL_TECNICO.md) y [QA](docs/continuidad-20261106/RESULTADOS_QA.md). La rama de revisión conserva la versión oficial y utiliza datos ficticios.

<img src="demo-web/assets/agecare-logo-transparente.png" alt="AgeCare" width="100">

# AgeCare · Interfaz de coordinación del cuidado

Aplicación web adaptable para coordinar a Familia, Cuidador, Médico y Adulto mayor. La experiencia prioriza teléfono y tablet, con cuentas, círculos privados y herramientas compartidas.

**Web del piloto:** [Abrir AgeCare](https://agecarevercelmvp.vercel.app/conectado) · **API:** [AgeCare-Backend](https://github.com/waltZk8/AgeCare-Backend)

## Funcionalidades integradas

- Registro, inicio de sesión, perfil visible y confirmación de correo.
- Invitaciones, integrantes y chat textual privado por círculo.
- Fichas básicas, controles con fecha/notas y galería familiar privada.
- Rutina compartida con horario de Santiago y registro de cumplimiento.
- Marketplace de cuidadores con publicación voluntaria, consultas, respuestas y estados.
- Asistente contextual, juegos, chistes, lectura en voz alta y ajustes de texto/tema.

Una cuenta Cuidador sin círculo inicia en consultas y perfil profesional. Aceptar disponibilidad no concede acceso a una persona; se requiere la invitación del responsable. Elegir un perfil Médico tampoco acredita habilitación profesional.

## Tecnologías y alcance móvil

La **web publicada** utiliza HTML, CSS y JavaScript modular y se despliega en Vercel. Consume FastAPI/PostgreSQL mediante un proxy del mismo origen. Brevo y NVIDIA se integran exclusivamente desde el backend.

El repositorio también conserva una **base Flutter/Dart** en `lib/`, con Riverpod, GoRouter, Dio y almacenamiento seguro. Su cobertura es independiente: los incrementos de la web no están trasladados automáticamente a Flutter. La APK y su validación en dispositivos físicos siguen pendientes.

## Estructura del repositorio

```text
demo-web/
  conectado/     Aplicación web con API y cuentas
  presentacion.html  Acceso al prototipo local de referencia
  assets/        Logo, tipografía e imágenes
  tests/         Pruebas de lógica y cliente HTTP
  scripts/       Recorridos de navegador y comprobaciones locales
lib/             Base Flutter organizada por funcionalidades
android/, ios/   Proyectos de plataforma Flutter
test/            Pruebas de la base Flutter
docs/            Estado, arquitectura, módulos y antecedentes
```

## Documentación

- [Índice de guías](docs/README.md)
- [Estado publicado y plan pendiente](docs/estado-y-plan.md)
- [Arquitectura web y base Flutter](docs/arquitectura.md)
- [Despliegue en Vercel](docs/despliegue-vercel.md)
- [Uso y desarrollo de la web conectada](docs/web-conectada.md)
- [Pruebas y evidencia para la presentación](docs/pruebas-y-evidencia.md)

## Correcciones del 26/10/2026

[Detalle de permisos, sesiones, invitaciones, avisos, archivos y verificación](docs/correcciones-20261026.md). Esta guía actualiza el alcance de las referencias históricas siguientes.

## Estado de entrega

La línea publicada incorpora el marketplace, la entrada del cuidador y la rutina compartida hasta el [PR #7](https://github.com/waltZk8/AgeCare-Frontend/pull/7). `/conectado` usa cuentas y datos persistentes del servidor; `/presentacion` conserva una referencia local con datos simulados.

Pulsera permanece en el [PR #8, en borrador](https://github.com/waltZk8/AgeCare-Frontend/pull/8) y depende del [Backend #10](https://github.com/waltZk8/AgeCare-Backend/pull/10). No está incorporada a la aplicación publicada. Medicación conectada, recuperación de contraseña y APK continúan pendientes. Avisos web y sesiones revocables se incorporan en la corrección del 26/10; su entrega en dispositivos físicos requiere validación.

El piloto utiliza datos ficticios. Los recorridos locales, pruebas automáticas y revisión adaptable no equivalen a validación clínica ni a evaluación con usuarios mayores en dispositivos físicos.
