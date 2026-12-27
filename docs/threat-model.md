# Modelo de amenazas (STRIDE)

Última revisión: 2026-12-27, al añadir el garaje, los informes, las compras, el asistente y la instalación por `.ipa`.
Se revisa al tocar el transporte, el protocolo, el almacenamiento, los informes o el asistente.

## Alcance

La app habla con un adaptador ELM327 barato, por Bluetooth LE o por Wi-Fi, y el adaptador habla con las
centralitas del coche. No hay servidor ni cuenta: la única red es la local, hacia el adaptador.

Activos, de más a menos grave:
1. **El coche.** Un comando de escritura mal enviado puede borrar códigos, dejar monitores sin completar
   antes de la ITV o, en el peor caso, alterar una centralita.
2. **El VIN.** Identifica el vehículo y, con otros datos, a su dueño: es un dato personal.
3. **El historial del garaje y los informes**: códigos, kilómetros y fechas.
4. **Las compras** (StoreKit 2).

Puntos de entrada:
- Lo que devuelve el adaptador, por Bluetooth LE o por TCP.
- Cualquier dispositivo que anuncie un servicio de adaptador conocido o que responda en la IP configurada.
- La IP y el puerto que escribe el usuario.
- Los datos guardados en el iPhone y los PDF que se exportan.
- El texto que se pasa al modelo de Foundation Models: la ficha y la pregunta del usuario.
- El `.ipa` sin firmar que publica CI.

Fuera de alcance: un adaptador malicioso tiene acceso directo al bus del coche y puede mandar lo que quiera
sin pasar por la app. La app no puede evitarlo; solo puede no pedírselo nunca.

## Amenazas y mitigaciones

| STRIDE | Amenaza | Mitigación | Estado |
|---|---|---|---|
| Suplantación | Un dispositivo que no es un adaptador anuncia `FFF0`, `FFE0` o `18F0` | El usuario elige el adaptador de la lista; perfil cerrado; toda respuesta se valida antes de interpretarla | Hecho |
| Suplantación | Otro equipo en la red Wi-Fi del adaptador responde en `192.168.0.10:35000` | Igual que arriba; solo IPv4 privadas; nunca datos móviles | Hecho |
| Manipulación | El adaptador o alguien en medio altera un comando y lo convierte en una escritura | La app solo puede enviar `ComandoAutorizado`, que solo crea la lista blanca; ningún servicio de escritura está en ella; el borrado (04) exige una confirmación de menos de 60 s con los códigos mostrados y no se reintenta | Hecho, con tests |
| Manipulación | El usuario borra en marcha, sin querer o sin saber qué pierde | Pantalla con los códigos, los avisos y una confirmación aparte; `Escaner` lee las revoluciones y la velocidad justo antes y no borra si alguna no es 0 (un híbrido en eléctrico circula con 0 rpm); si el coche no las da, lo tiene que confirmar el usuario | Hecho, con tests |
| Manipulación | Respuestas falsas o corruptas llevan a un diagnóstico erróneo | Validación de longitud, formato, servicio y PID; respuestas negativas descartadas; la gravedad sale de fichas revisadas y la app informa, no certifica | Hecho en el núcleo; fichas pendientes |
| Manipulación | Un código sin valorar o una lectura incompleta acaban en un "puedes conducir" | `VeredictoGeneral`: con un código sin ficha revisada nunca dice que se puede conducir; sin códigos avisa de que la lectura no lo ve todo; el parpadeo del testigo solo puede endurecer la respuesta | Hecho, con tests |
| Manipulación | El conductor se distrae mirando los datos en vivo | Se lee primero la velocidad: si alguna centralita da más de 0 no se pide ni se enseña nada más, y la pantalla pide aparcar. Si el coche no da la velocidad, solo queda el aviso en pantalla | Hecho, con tests |
| Repudio | El vendedor borra los códigos antes de enseñar el coche | El informe de compraventa muestra los kilómetros y el tiempo desde el último borrado, los monitores sin completar y el recorrido con el testigo | Hecho, con tests |
| Repudio | Un informe hecho con datos de demostración o de otro coche pasa por real | El PDF de demostración lleva una marca en cada página; cada informe exige una lectura nueva hecha en esa pantalla | Hecho; la marca, sin test |
| Revelación | El VIN acaba en los registros del sistema | `VIN` se enmascara en `description`; solo `Logger` con `privacy: .private`; CI prohíbe `print`, `NSLog` y `privacy: .public` | Hecho |
| Revelación | El VIN de un coche ajeno acaba en el repositorio con una captura | `scripts/capturar_coche.py` lo sustituye en memoria antes de guardar; si no puede asegurarlo, la captura va a `capturas/brutas/`, sin versionar; rechaza matrículas en la descripción; CI repasa las versionadas | Hecho, con tests. Falta probarlo con coches reales |
| Revelación | El VIN y los códigos viajan sin cifrar por Bluetooth LE o por la Wi-Fi abierta del adaptador | Inevitable con adaptadores ELM327: se dice en la ayuda; el VIN se lee una vez por sesión | Aceptado |
| Revelación | Garaje e informes legibles con el iPhone bloqueado | Protección de datos completa en `garaje.json` y en los PDF (ADR-0030); "Borrar todos mis datos" en Ajustes. Van en la copia de seguridad del iPhone, con su cifrado | Hecho. La protección solo se puede comprobar en un iPhone |
| Revelación | El VIN sale en un PDF o en un CSV que el usuario comparte | El VIN se puede ocultar en el informe de compraventa; el CSV de datos en vivo no lo lleva; nada se comparte sin que el usuario lo pida | Hecho |
| Revelación | El nombre del coche se ve en una notificación con el iPhone bloqueado | El nombre lo elige el usuario; los avisos no llevan VIN ni códigos; desactivados hasta que los pide | Aceptado |
| Revelación | La app manda datos fuera del iPhone | Sin `URLSession`, WebKit ni SDK de terceros; Network solo en `EnlaceWiFi.swift`; CI lo comprueba en cada push | Hecho |
| Denegación de servicio | El adaptador no manda nunca el prompt o inunda de datos | Acumulador limitado a 8 KB; tiempo máximo propio en cada petición, conexión y escritura; tope de 64 periféricos en la búsqueda | Hecho, con tests |
| Denegación de servicio | Un clon se cuelga en mitad del escaneo | Reintentos acotados ante errores del bus; desconexión limpia que cierra todas las peticiones; cancelación | Hecho, con tests |
| Elevación de privilegios | Código nuevo envía un comando fuera de la lista blanca | El tipo `ComandoAutorizado` solo se crea en `ObdNucleo`; un test recorre un escaneo y comprueba cada comando recibido por el simulador | Hecho |
| Elevación de privilegios | Texto del adaptador o del usuario manipula al asistente de IA | El asistente no tiene herramientas ni toca el coche; solo recibe una ficha revisada y la pregunta, limitada a 200 caracteres; no puede cambiar el veredicto, que lo pinta la ficha (ADR-0021) | Hecho. Falta medir sus respuestas en un iPhone |
| Manipulación | El usuario altera las preferencias para tener informes sin pagar | Los informes comprados se cuentan en `UserDefaults`; sin servidor no hay forma de impedirlo | Aceptado |
| Manipulación | Alguien reparte un `.ipa` alterado | Descargarlo solo de las ejecuciones de CI de este repositorio; las acciones van fijadas a un commit y XcodeGen a su SHA-256 | Aceptado mientras no haya TestFlight |
| Revelación | La compilación con todo incluido queda al alcance de cualquiera | El repositorio es público y sus artefactos se pueden descargar (ADR-0031) | Aceptado; quitar el paso al publicar |

## Pendiente

- Confirmar el comportamiento real de los clones con capturas (Hito 1): respuesta pendiente `7F xx 78`,
  `LV RESET` y `ERR94` a mitad de sesión.
- Comprobar en un iPhone la protección de datos, las compras en el entorno de pruebas y las respuestas del asistente.
