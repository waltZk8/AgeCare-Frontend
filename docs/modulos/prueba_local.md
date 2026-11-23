# Prueba local en el emulador (backend con datos ficticios)

Estado: guía escrita por Claude el 21 de noviembre de 2026 tras ejecutar el arnés
de verdad. Es solo para pruebas en tu equipo. No toca Render, Neon ni producción.

## Qué resuelve
La API publicada en Render aún no tiene las rutas nuevas (noticias, soporte,
términos, eventos). Este arnés levanta un backend local con una base PostgreSQL 16
desechable y datos ficticios, y el emulador de Android Studio se conecta a él.

## Requisitos
- Docker Desktop abierto y con "Engine running".
- Python 3 instalado (el script crea su propio entorno `.venv-localqa`).
- Un emulador Android creado en Android Studio.

## Paso 1. Levantar el backend local
En PowerShell:

```powershell
cd C:\Users\vrrus\Documents\AgeCare_Proyecto_Maestro\codigo\backend
powershell -ExecutionPolicy Bypass -File .\scripts\local_qa\run_local_qa.ps1
```

La primera vez instala dependencias y tarda unos minutos. Cuando veas
`Uvicorn running on http://0.0.0.0:8000` está listo. Deja esa ventana abierta.
El script genera una contraseña aleatoria para la base en `.env.localqa`
(archivo ignorado por git) y se niega a funcionar contra cualquier servidor que
no sea tu propio equipo.

## Paso 2. Ejecutar la app
1. Abre `codigo\frontend` en Android Studio y deja que sincronice.
2. Elige tu emulador.
3. En la lista de configuraciones elige **AgeCare local (emulador)** y pulsa Run.
   Esa configuración pasa `API_BASE_URL=http://10.0.2.2:8000` (dirección de tu PC
   vista desde el emulador) y activa eventos de uso, soporte y términos.

Solo en compilaciones debug se permite tráfico sin cifrar hacia `10.0.2.2` y
`localhost`. Release no cambia.

## Cuentas ficticias
Cuatro cuentas ya confirmadas: Familiar, Cuidadora, Adulto mayor y Médico, con
correos `familia.qa@`, `cuidadora.qa@`, `adultomayor.qa@` y `medico.qa@`
(`example.com`). La contraseña ficticia está en la constante `DEMO_PASSWORD` de
`codigo\backend\scripts\local_qa\seed_local_qa.py`. No se copia aquí.

## Ver las noticias
Entra como Adulto mayor: Inicio → Mi espacio → Noticias positivas. Verás 5 noticias
de demostración con el prefijo `[DEMO]`. Son ficticias a propósito y solo existen en
esta base desechable; el feed real no publica contenido de prueba.
Comprobado por API (21-11-2026): Adulto mayor y Familiar reciben las 5 noticias;
Cuidadora y Médico reciben 403; sin sesión, 401.

## Detener y limpiar
- Ctrl+C en la ventana del backend.
- Eliminar el contenedor: `docker rm -f agecare_local_qa`
- Opcional: borrar `codigo\backend\.env.localqa` y `codigo\backend\.venv-localqa`.
Al volver a ejecutar el script la base se recrea desde cero.

## Qué NO prueba
- Producción, Render, Neon ni su rendimiento.
- Correo real (Brevo no está configurado): no se pueden registrar cuentas nuevas
  con código; usa las cuentas ficticias.
- Notificaciones push, Spike/wearable real, ni iOS.
- Un teléfono físico: requeriría la IP de tu PC en lugar de `10.0.2.2`.
- Voz en voz alta y apertura de enlaces: dependen del emulador y de las voces
  instaladas; quedan por validar en el dispositivo.
