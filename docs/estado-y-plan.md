# Estado de la app móvil

Versión 1.0.0+1, cerrada el 14-12-2026.

## Disponible en main

Inicio y ficha del círculo, invitaciones y acceso asistido, chat y fotos, agenda y controles, medicación, bandeja de avisos, noticias, juegos y consultas entre familiares y cuidadoras. Las acciones dependen del rol y la membresía. Una sola sesión activa por cuenta y una sola ficha activa por cuenta Familia.

El perfil médico no tiene chat; ve signos vitales y documentos clínicos. Hay Marketplace de cuidadoras y artículos, planes Gratis y Pro, y aceptación obligatoria de términos.

Panel de signos del reloj (pulso, pasos, oxígeno y sueño): resumen en Inicio y pantalla «Reloj inteligente» para el adulto mayor; vista detallada con color para familiar, cuidadora y médico. Sueño y oxígeno requieren autorización aparte. Ver [reloj](modulos/wearable.md).

El asistente requiere que el servidor tenga habilitado el proveedor.

## Avisos y recordatorios (Android)

Avisos con FCM, alarma local de ayuda y recordatorios programados. El [README](../README.md) documenta el identificador Android, la configuración requerida y sus límites.

## Pendiente de comprobación

Un reloj físico y los avisos remotos en iOS, que faltan por la cuenta de Apple de pago y `GoogleService-Info.plist`. Los recorridos principales, los avisos con FCM y el panel de signos se probaron en teléfonos y tablets, sin fallas. El conteo doble de pasos se conoce y queda sin corregir (ver el README). El [alcance de pruebas](pruebas-y-evidencia.md) detalla qué se puede comprobar localmente.
