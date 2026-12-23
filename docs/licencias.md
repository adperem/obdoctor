# Licencias

Licencias, versiones y fecha de comprobación de cada dependencia, herramienta y fuente de datos. Toda entrada nueva se propone antes y, si es un paquete de SwiftPM, entra también en `docs/dependencias-permitidas.json`. Lo que va en la app (dependencias y datos) se muestra en la pantalla de licencias, `Obdoctor/Features/Ajustes/LicenciasView.swift`: hay que cambiar los dos a la vez.

## En la app
Ninguna dependencia todavía.

| Componente | Versión | Licencia | Uso | Comprobado |
|---|---|---|---|---|
| GRDB.swift | 7.12.1 | MIT | Prevista para el Hito 3: almacenamiento local | 2026-12-10 (licencia; la versión se revisa al añadirla) |

## Datos
| Fuente | Versión | Licencia | Uso | Comprobado |
|---|---|---|---|---|
| OBDex (`github.com/foerbsnavi/OBDex`) | commit `9ba1ffa095f3140d9e21b985b322ddea3134bb60`, fijado en `scripts/importar_obdex.py` e importado en `Packages/Conocimiento` (9.533 códigos genéricos, sin PID todavía) | Datos CC0-1.0 (`LICENSE-DATA`); scripts MIT | Base de los códigos de avería y PID. Las fichas son propias y los títulos en español, traducciones propias generadas con `scripts/generar_titulos.py`. Cita voluntaria: "Datos de códigos OBD-II: obdex (CC0-1.0)" | 2026-12-10 |

La norma SAE J2012 sigue protegida por copyright: no se copia texto suyo ni de manuales de fabricante.

## Herramientas de compilación (no van en la app)
| Herramienta | Versión | Licencia | Uso | Comprobado |
|---|---|---|---|---|
| XcodeGen | 2.49.0 (SHA-256 en `ci.yml`) | MIT | Genera el `.xcodeproj` en CI | 2026-12-10 |

## Descartadas
| Componente | Motivo |
|---|---|
| ELM327-emulator | CC BY-NC-SA 4.0, no comercial. Se escribe un simulador propio en Swift. |
