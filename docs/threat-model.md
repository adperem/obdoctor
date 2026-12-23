# Modelo de amenazas (STRIDE)

Última revisión: 2026-12-24, al añadir el veredicto general, los datos congelados y los datos en vivo.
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
- El texto que se pasa al modelo de Foundation Models (pendiente).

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
| Repudio | El usuario borra códigos antes de vender el coche y lo niega | El informe de compraventa muestra los kilómetros y minutos desde el último borrado y los monitores sin completar | Lectura hecha; informe pendiente |
| Revelación | El VIN acaba en los registros del sistema | `VIN` se enmascara en `description`; solo `Logger` con `privacy: .private`; CI prohíbe `print`, `NSLog` y `privacy: .public` | Hecho |
| Revelación | El VIN de un coche ajeno acaba en el repositorio con una captura | `scripts/capturar_coche.py` lo sustituye en memoria antes de guardar; si no puede asegurarlo, la captura va a `capturas/brutas/`, sin versionar; rechaza matrículas en la descripción; CI repasa las versionadas | Hecho, con tests. Falta probarlo con coches reales |
| Revelación | El VIN y los códigos viajan sin cifrar por Bluetooth LE o por la Wi-Fi abierta del adaptador | Inevitable con adaptadores ELM327: se dice en la ayuda; el VIN se lee una vez por sesión | Aceptado |
| Revelación | Garaje e informes legibles en una copia de seguridad o con el iPhone bloqueado | Protección de datos completa en la base de datos (ADR-0013 por confirmar); el VIN se puede ocultar en el PDF | Pendiente |
| Revelación | La app manda datos fuera del iPhone | Sin `URLSession`, WebKit ni SDK de terceros; Network solo en `EnlaceWiFi.swift`; CI lo comprueba en cada push | Hecho |
| Denegación de servicio | El adaptador no manda nunca el prompt o inunda de datos | Acumulador limitado a 8 KB; tiempo máximo propio en cada petición, conexión y escritura; tope de 64 periféricos en la búsqueda | Hecho, con tests |
| Denegación de servicio | Un clon se cuelga en mitad del escaneo | Reintentos acotados ante errores del bus; desconexión limpia que cierra todas las peticiones; cancelación | Hecho, con tests |
| Elevación de privilegios | Código nuevo envía un comando fuera de la lista blanca | El tipo `ComandoAutorizado` solo se crea en `ObdNucleo`; un test recorre un escaneo y comprueba cada comando recibido por el simulador | Hecho |
| Elevación de privilegios | Texto del adaptador o del usuario manipula al asistente de IA | El asistente solo redacta a partir de las fichas; nunca decide la gravedad ni el "¿puedo conducir?" (ADR-0021) | Pendiente |

## Pendiente

- Confirmar el comportamiento real de los clones con capturas (Hito 1): respuesta pendiente `7F xx 78`,
  `LV RESET` y `ERR94` a mitad de sesión.
- Revisar este documento al escribir el almacenamiento, los informes y el asistente.
