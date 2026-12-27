# Licencias

Licencias, versiones y fecha de comprobación de cada dependencia, herramienta y fuente de datos. Toda entrada nueva se propone antes y, si es un paquete de SwiftPM, entra también en `docs/dependencias-permitidas.json`. Lo que va en la app (dependencias y datos) se muestra en la pantalla de licencias, `Obdoctor/Features/Ajustes/LicenciasView.swift`: hay que cambiar los dos a la vez.

## En la app
Ninguna dependencia todavía.

| Componente | Versión | Licencia | Uso | Comprobado |
|---|---|---|---|---|
| GRDB.swift | 7.12.1 | MIT | No se usa en la v1: el garaje es un archivo JSON (ADR-0030) | 2026-12-10 |

## Datos
| Fuente | Versión | Licencia | Uso | Comprobado |
|---|---|---|---|---|
| OBDex (`github.com/foerbsnavi/OBDex`) | commit `9ba1ffa095f3140d9e21b985b322ddea3134bb60`, fijado en `scripts/importar_obdex.py` e importado en `Packages/Conocimiento` (9.533 códigos genéricos, sin PID todavía) | Datos CC0-1.0 (`LICENSE-DATA`); scripts MIT | Base de los códigos de avería y PID. Las fichas son propias y los títulos en español, traducciones propias generadas con `scripts/generar_titulos.py`. Cita voluntaria: "Datos de códigos OBD-II: obdex (CC0-1.0)" | 2026-12-10 |
| Real Decreto 920/2017, anexo I (BOE-A-2017-12841) | texto consolidado a 18-09-2024 | Disposición oficial, sin derechos de autor (art. 13 de la Ley de Propiedad Intelectual) | Reglas de la revisión previa a la ITV, con su apartado (`itv-es.json`) | 2026-12-27 |

La norma SAE J2012 sigue protegida por copyright: no se copia texto suyo ni de manuales de fabricante.

## Herramientas de compilación (no van en la app)
| Herramienta | Versión | Licencia | Uso | Comprobado |
|---|---|---|---|---|
| XcodeGen | 2.49.0 (SHA-256 en `ci.yml`) | MIT | Genera el `.xcodeproj` en CI | 2026-12-10 |
| actions/checkout | 7.0.1, fijada por commit | MIT | Descarga el código en CI | 2026-12-27 |
| actions/upload-artifact | 7.0.2, fijada por commit | MIT | Publica el `.ipa` | 2026-12-27 |

## Descartadas
| Componente | Motivo |
|---|---|
| ELM327-emulator | CC BY-NC-SA 4.0, no comercial. Se escribe un simulador propio en Swift. |
