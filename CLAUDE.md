# Obdoctor

App iOS de diagnóstico del coche por OBD-II, en español y para España. Con un adaptador barato responde a tres momentos: se ha encendido un testigo, toca pasar la ITV y se va a comprar o vender un usado. "Obdoctor" es el nombre del proyecto; el comercial está pendiente.

El contexto del proyecto (estado, sesiones, ADR y diseño) vive en el vault personal de notas, en `proyectos/obdoctor/`. Este archivo recoge lo que hace falta para trabajar en el código.

## Requisitos duros (no negociables)
- **Solo lectura.** Ningún comando al coche fuera de la lista blanca de `ObdNucleo`. Borrar códigos (modo 04) solo tras confirmación explícita del usuario, y un test lo comprueba. Nada de codificar ni escribir en centralitas.
- **La gravedad y el "¿puedo conducir?" salen siempre de las fichas**, nunca del modelo de IA. Una ficha sin revisar nunca dice "puedes conducir".
- **Sin servidor ni cuenta.** La única red es la local, hacia el adaptador Wi-Fi, y solo desde los archivos de `scripts/red-local-permitida.txt`, siempre a una IPv4 privada. Nada de `URLSession`, WebKit ni URL literales, salvo los enlaces legales de `scripts/urls-permitidas.txt`.
- **Sin telemetría, analítica ni crash reporters de terceros** (ADR-0023). Compras con StoreKit 2 directamente.
- **Logs:** solo `Logger` (os) y cualquier valor dinámico con `privacy: .private`. Prohibidos `print`, `NSLog`, `debugPrint`, `dump` y `privacy: .public`. El VIN es un dato personal: nunca en logs.
- **Lo que devuelve el adaptador es entrada no confiable.** Se valida longitud, formato y rango antes de interpretarlo; una respuesta rara da error, nunca un cuelgue.
- **Cada regla de ITV lleva la versión del manual del que sale.** La app informa, no certifica.
- Toda dependencia nueva se propone antes y se añade a `docs/dependencias-permitidas.json` con versión y revisión exactas. CI falla si aparece una que no está. En la v1 no hay ninguna (ADR-0030).

## Decisiones de arquitectura
Los ADR completos están en el vault (`proyectos/obdoctor/decisiones/`, desde la adr-0018). Resumen:
- **Plataforma**: solo iPhone, iOS 26 como mínimo, Swift 6 (modo de lenguaje 6, concurrencia estricta) y SwiftUI.
- **Transporte**: Bluetooth LE como vía principal, con `bluetooth-central` y restauración de estado; Wi-Fi solo en primer plano; MFi aplazado (ADR-0019).
- **IA**: Foundation Models en el iPhone, apoyada en las fichas (ADR-0021).
- **Base de códigos**: datos de OBDex (CC0-1.0) importados de un commit fijo, con fichas propias en español (ADR-0024).
- **Paquetes SwiftPM**, con la lógica probada con `swift test` sin simulador:
  - `ObdNucleo`: protocolo ELM327, PID según SAE J1979, códigos de avería, lista blanca de comandos y `Escaner`, que habla con el adaptador a través del protocolo `CanalELM`. El canal solo acepta un `ComandoAutorizado`, que solo crea `ListaBlanca.autorizar`. El mismo paquete trae `SimuladorELM`: un ELM327 con coches de prueba y `CanalSimulado`, para los tests y el coche de demostración.
  - `ObdTransporte`: `CanalSerie` (un `CanalELM` sobre cualquier `EnlaceSerie`: una sola petición en vuelo, respuesta acumulada hasta `>` con límite y tiempo máximo propio) y `CentralBLE` (Core Bluetooth en el hilo principal, perfil cerrado de adaptadores en `PerfilBLE`, restauración de estado). `ConectorWiFi` (TCP con Network solo en `EnlaceWiFi.swift`, a una `DireccionAdaptador` que solo admite IPv4 privadas, y solo en primer plano). El modo demo usa `CanalSimulado` de `SimuladorELM`. `SesionDiagnostico` (`@Observable`, hilo principal) es lo que ven las vistas: fases de búsqueda, conexión, escaneo, borrado y datos en vivo, y los errores ya traducidos a `FalloSesion`. Core Bluetooth solo se prueba con un adaptador real; el resto, con `swift test`.
  - `Conocimiento`: `BaseConocimiento` con los códigos de OBDex (`Recursos/obdex.json`, generado por `scripts/importar_obdex.py` desde el commit fijado; no se edita a mano) y las fichas propias en español (`Recursos/fichas-es.json`). Una ficha solo da gravedad y "¿puedo conducir?" si tiene `revision` con quién y cuándo y su huella de origen coincide con OBDex. `VeredictoGeneral` da la respuesta para el coche entero: manda la ficha más estricta, con un código sin ficha revisada nunca dice que se puede conducir, y con fallos de encendido y el testigo parpadeando (lo dice el usuario) hay que parar. Los códigos sin ficha llevan un título en español generado (`Recursos/titulos-es.json`, no se edita a mano), sin revisar: la app lo marca siempre como traducción automática y nunca le pone veredicto. También las reglas de la ITV (`Recursos/itv-es.json`, con norma y apartado), el calendario de inspecciones y la valoración de la batería.
  - `Garaje`: coches, historial, recordatorios, plan de avisos y su archivo JSON con protección de datos (ADR-0030).
  - `Informes`: las señales del informe de compraventa. El PDF lo dibuja la app.
- **Simulador propio de ELM327** en Swift para los tests y el coche de demostración. ELM327-emulator no sirve: es CC BY-NC-SA.
- **Proyecto Xcode generado con XcodeGen** desde `project.yml`. El `.xcodeproj` no se versiona. No hay Mac: todo se compila y se prueba en GitHub Actions.

## Comandos
No se puede compilar la app en este PC (Windows). Los paquetes sí se prueban aquí en Linux, con la imagen `swift:6.2` de Docker y sustituyendo en una copia `CentralBLE.swift` y `EnlaceWiFi.swift`, que usan Core Bluetooth y Network. Lo que sí corre aquí (Python 3.10 o superior, solo biblioteca estándar, siempre con `-I`):
- `python -I scripts/verificar_codigo.py`
- `python -I scripts/verificar_dependencias.py`
- `python -I scripts/verificar_conocimiento.py`: fichas frente a OBDex (campos, combinaciones de gravedad y conducción, huellas de origen).
- `python -I scripts/generar_titulos.py`: títulos en español de los códigos sin ficha, a partir de `scripts/glosario-titulos.txt`. Se ejecuta al cambiar el glosario, añadir fichas o subir de commit; con `--comprobar` (en CI) falla si el JSON no está al día.
- `python -I scripts/importar_obdex.py <clon de OBDex en el commit fijado>`: solo al subir de commit; revisar el diff.
- `python -I scripts/capturar_coche.py capturar --coche "<marca, modelo, motor y año>" --adaptador "<modelo>"`: lee un coche real por Wi-Fi, solo lectura, y guarda la captura en `capturas/` con el VIN sustituido. Si no puede asegurarlo, la deja en `capturas/brutas/`. `verificar` repasa las versionadas y `anonimizar` reintenta una bruta. Sus tests: `scripts/probar_capturar_coche.py`.
- `python -I scripts/documento_revision.py`: documento para que alguien de taller revise las fichas, en `salida/` (no se versiona). Se regenera al cambiar fichas.

Para instalarla en un iPhone sin cuenta de desarrollador, CI publica un `.ipa` sin firmar con todo Pro incluido (condición `PRO_INCLUIDO`, ADR-0031): ver `docs/instalar.md`.

En CI (`.github/workflows/ci.yml`): un trabajo en Ubuntu con las comprobaciones y los tests del script de captura, y otro en la imagen `macos-26-intel` (temporal, porque no había máquinas arm64; antes de publicar hay que volver a arm64 y probar también con `xcode-27`) con:
- XcodeGen 2.49.0 descargado con su SHA-256 comprobado y `xcodegen generate`.
- `swift test` de cada paquete de `Packages/`.
- Resolución de paquetes y `verificar_dependencias.py --checkouts`.
- `xcodebuild test`, con el simulador que elige `scripts/elegir_simulador.py`.

Las dependencias remotas se declaran con versión exacta. Los `Package.resolved` no se versionan.

## Convenciones
- Código, nombres de dominio y comentarios en español (`Escaneo`, `FichaCodigo`, `ReglaInspeccion`). Los identificadores sin tildes ni eñes.
- Sin flechas en comentarios ni en documentos (ni ASCII ni Unicode).
- Textos de la interfaz en `Localizable.xcstrings` (español como idioma de desarrollo). Tuteo, frases cortas y sin alarmismo.
- Accesibilidad: estilos de texto del sistema, `accessibilityLabel` en los controles propios, respetar Reducir movimiento y el semáforo siempre con texto, nunca solo color.
- La lógica sin UIKit ni SwiftUI va en los paquetes, con tests. Las vistas solo componen.
- Tipos `Sendable` por defecto. Nada de `@unchecked Sendable` sin comentario que lo justifique.
- Tests con Swift Testing.
- Commits pequeños en español, en la rama `master`. Los push los hace Adrian.
- Antes de dar algo por terminado, pasa las dos comprobaciones de `scripts/`. Si se toca Swift, no está terminado hasta que CI esté en verde: aquí no se puede compilar.
- Identificador de bundle provisional `com.adperem.obdoctor`. Se decide con el nombre comercial.
- Las capturas de coches reales sin anonimizar (VIN) van en `capturas/brutas/`, que no se versiona.

## Documentos
- `docs/licencias.md`: licencias, versiones y fecha de comprobación de dependencias, datos y herramientas.
- `docs/dependencias-permitidas.json`: lista blanca de paquetes de SwiftPM.
- `docs/threat-model.md`: modelo de amenazas STRIDE. Se revisa al tocar el transporte, el protocolo, el almacenamiento, los informes o el asistente.
