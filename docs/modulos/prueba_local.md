# Prueba local en el emulador (backend con datos ficticios)

Guía de QA local con datos ficticios.

## Qué resuelve
El arnés levanta una API local con una base PostgreSQL 16 desechable y datos
ficticios para el emulador de Android Studio.

## Requisitos
- Docker Desktop abierto y con "Engine running".
- Python 3 instalado (el script crea su propio entorno `.venv-localqa`).
- Un emulador Android creado en Android Studio.

## Paso 1. Levantar el backend local
Desde la raíz del backend, en PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\local_qa\run_local_qa.ps1
```

La primera vez instala dependencias y tarda unos minutos. Cuando veas
`Uvicorn running on http://0.0.0.0:8000` está listo. Deja esa ventana abierta.
El script genera una contraseña aleatoria para la base en `.env.localqa`
(archivo ignorado por git) y se niega a funcionar contra cualquier servidor que
no sea tu propio equipo.

## Paso 2. Ejecutar la app
1. Abre la raíz del repositorio móvil en Android Studio y deja que sincronice.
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
`scripts/local_qa/seed_local_qa.py` del backend.

## Ver las noticias
Entra como Adulto mayor y selecciona Alegrías en la navegación del círculo. Verás 5 noticias
de demostración con el prefijo `[DEMO]`. Son ficticias a propósito y solo existen en
esta base desechable; el feed real no publica contenido de prueba.
Comprobado por API (21-11-2026): Adulto mayor y Familiar reciben las 5 noticias;
Cuidadora y Médico reciben 403; sin sesión, 401.

## Detener y limpiar
- Ctrl+C en la ventana del backend.
- Eliminar el contenedor: `docker rm -f agecare_local_qa`
- Los archivos locales de QA están en la raíz del backend.
Al volver a ejecutar el script la base se recrea desde cero.

## Qué NO prueba
- Producción, Render, Neon ni su rendimiento.
- Correo real (Brevo no está configurado): no se pueden registrar cuentas nuevas
  con código; usa las cuentas ficticias.
- Notificaciones push, Spike/wearable real, ni iOS.
- Un teléfono físico. Para conectarlo al mismo backend local en debug, usa el reenvío USB con `adb reverse` y `localhost` descrito en el [README](../../README.md).
- Voz en voz alta y apertura de enlaces: dependen del emulador y de las voces
  instaladas; quedan por validar en el dispositivo.
