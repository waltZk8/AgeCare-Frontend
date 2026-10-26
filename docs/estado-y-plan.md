# Estado publicado y plan de desarrollo

**Actualización 26/10/2026:** la entrega de [correcciones de producto](correcciones-20261026.md) actualiza permisos, sesiones, invitaciones, archivos y avisos. El resto de esta página conserva el corte histórico del 17/10.

Corte documental: 17 de octubre de 2026. La línea publicada llega al incremento de rutina del 15/10. La publicación registrada y los recorridos de prueba son evidencias diferentes; una función puede estar desplegada y conservar validaciones pendientes.

## Funciones incorporadas

| Área | Alcance actual |
|---|---|
| Acceso | Registro/login, cuatro perfiles declarados, confirmación y reenvío de correo |
| Círculo | Fichas por membresía, integrantes e invitaciones ligadas a correo/rol |
| Chat | Texto persistente, autor/rol del servidor y actualización cada cinco segundos en la sección |
| Controles | Fecha y notas, edición con versión y permisos del círculo; sin archivos |
| Fotos | Carga por Familia y galería privada del círculo con cuotas |
| Rutina | Actividades por fecha/hora de Santiago, edición y cumplimiento compartido |
| Marketplace | Perfil voluntario de Cuidador, catálogo, consulta/respuesta y aceptación/descarte |
| Asistente | Ficha/notas, hasta 20 controles y hasta 20 actividades de los próximos siete días; sin escritura |
| Accesibilidad y diversión | Texto hasta 200 %, temas, voz local, chistes y tres juegos |

La confirmación de correo se comprobó mediante recepción y estado confirmado por el usuario. Fotos, controles y lectura también fueron comprobados por el usuario. Los recorridos de marketplace, incorporación del cuidador y rutina se documentaron con API/base efímeras locales; sus despliegues y archivos publicados se comprobaron por separado. Falta revisión integral entre perfiles en producción y en dispositivos físicos.

## Trazabilidad de entregas

- Perfiles, círculo y correo: [Frontend #2](https://github.com/waltZk8/AgeCare-Frontend/pull/2) y ajustes [#3](https://github.com/waltZk8/AgeCare-Frontend/pull/3).
- Fotos, controles y lectura: [Frontend #4](https://github.com/waltZk8/AgeCare-Frontend/pull/4), con Backend #7.
- Marketplace: [Frontend #5](https://github.com/waltZk8/AgeCare-Frontend/pull/5), con Backend #8.
- Entrada de Cuidador sin círculo: [Frontend #6](https://github.com/waltZk8/AgeCare-Frontend/pull/6).
- Rutina compartida: [Frontend #7](https://github.com/waltZk8/AgeCare-Frontend/pull/7), con Backend #9.

## Desarrollo en borrador, separado de main

[Frontend #8](https://github.com/waltZk8/AgeCare-Frontend/pull/8) y [Backend #10](https://github.com/waltZk8/AgeCare-Backend/pull/10): pulsera simulada persistente, adaptador Spike desactivado y preparación Docker API/base. Prueba de migración pospuesta; no fusionados. No existe acceso Spike confirmado ni prueba con wearable físico, y Docker no se ejecutó en el entorno de revisión.

La simulación local no acredita por sí sola la actividad 32 del cronograma, que menciona Spike API. Su cierre exige la integración real o un cambio de alcance formalmente aprobado.

## Trabajo pendiente

1. Validar los recorridos publicados entre perfiles y en teléfono/tablet físicos; registrar defectos y accesibilidad con usuarios.
2. Completar la actividad 32 cuando se retome: PostgreSQL aislado y concurrencia; acceso autorizado a Spike, vinculación y comprobación del proveedor. Mantener presupuesto adicional cero.
3. Definir permisos, trazabilidad y criterios de aceptación para medicamentos, administración y avisos antes de implementarlos. Rutina actual no envía recordatorios.
4. Recuperación de contraseña, revocación/rotación de sesiones y revocación de acceso al círculo.
5. Moderación/verificación profesional y reapertura de consultas, según prioridad acordada.
6. Integración y empaquetado Android, permisos del dispositivo, voz y pruebas físicas. Contenerización no sustituye esta entrega.

Salud detallada, medicinas, notificaciones, audio/adjuntos del chat y SOS del prototipo local no están integrados automáticamente en la web conectada. No atribuir a producción las funciones de `/presentacion`.
