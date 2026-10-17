# Pruebas y evidencia para la presentación

## Qué mostrar en la diapositiva del repositorio

1. **Estructura:** raíz y README de este repositorio; abrir `demo-web/conectado` para los módulos y el repositorio backend para `app`, `alembic` y `tests`.
2. **Trazabilidad:** un PR fusionado con su cambio funcional, por ejemplo [rutina #7](https://github.com/waltZk8/AgeCare-Frontend/pull/7) y [backend #9](https://github.com/waltZk8/AgeCare-Backend/pull/9), junto a su historial de commits.
3. **Pruebas:** salida de una ejecución fechada y un caso relevante de [tests](../demo-web/tests) / [backend tests](https://github.com/waltZk8/AgeCare-Backend/tree/main/tests).
4. **Demostración:** recorrido entre cuentas ficticias del mismo círculo y comprobación de una cuenta ajena. Captura de la aplicación o video como respaldo.

Una captura del árbol prueba organización; los commits/PR prueban trazabilidad; una ejecución de tests prueba los casos ejecutados. Ninguna de esas evidencias, por sí sola, acredita usabilidad o funcionamiento integral.

## Resultados registrados por línea

| Línea | Registro disponible | Alcance |
|---|---|---|
| Publicada hasta rutina, 15/10 | 53 pruebas Node y 61 Python aprobadas | Incluye pruebas históricas del prototipo y casos de API; recorridos locales con cuentas ficticias |
| Pulsera en borrador, 17/10 | 54 Node y 73 Python aprobadas | API/base SQLite efímeras, proveedor Spike sustituido; no atribuir estos totales a main |
| Prototipo del 11/10 | 44 pruebas y 28 grupos de navegador registrados | Solo referencia local; [detalle histórico](historico/validacion-prototipo-20261011.md) |

Las cifras anteriores son registros de sus revisiones. Esta actualización de documentación comprueba enlaces y cambios exclusivamente Markdown; no repite ni presenta como nuevas las pruebas funcionales anteriores.

## Reproducción

Desde `demo-web`, con Node disponible:

```text
node --test tests/*.test.mjs
```

Los scripts de navegador en [scripts](../demo-web/scripts) requieren Playwright/Chromium. `qa-connected-navigation.cjs` usa API simulada. `qa-marketplace.cjs` y `qa-shared-care.cjs` requieren API/base efímeras locales y correo sustituido, con `QA_BACKEND_URL` y `QA_OUTPUT_DIR` externo. No apuntarlos a producción ni desplegar el sustituto `/__qa/mail`.

Para API: seguir la [guía de desarrollo del backend](https://github.com/waltZk8/AgeCare-Backend/blob/main/docs/desarrollo-local.md).

## Límites de lo comprobado

Se revisaron tamaños de móvil/tablet, tema oscuro y texto 200 % en Chromium. No equivale a probar teléfono/tablet físicos, Android WebView o lectores de pantalla reales. Los tests con SQLite no prueban concurrencia PostgreSQL. Las respuestas de correo/IA sustituidas no prueban al proveedor real. La confirmación de correo recibida por el usuario se registra como evidencia independiente.

No hay medición de cobertura de código, porcentaje de usabilidad ni validación clínica que pueda inferirse de los conteos. Para la captura, evitar correos personales, códigos de invitación, tokens y variables privadas.
