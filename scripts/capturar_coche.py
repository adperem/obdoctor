"""Captura las respuestas de un coche real con un adaptador ELM327 Wi-Fi, para los tests de ObdNucleo.

Uso, con el PC unido a la red Wi-Fi del adaptador, el adaptador enchufado y el contacto puesto:
    python -I scripts/capturar_coche.py capturar --coche "Seat Ibiza 1.6 TDI 2012" --adaptador "Clon Wi-Fi v1.5"
    python -I scripts/capturar_coche.py anonimizar capturas/brutas/<archivo>.json
    python -I scripts/capturar_coche.py verificar

- Solo lectura: envía la misma secuencia que la app y solo comandos de su lista blanca (ADR-0020).
  No puede borrar códigos: el servicio 04 no está en la lista.
- El VIN se sustituye en memoria por uno inventado que conserva el fabricante. El real solo llega al
  disco, en capturas/brutas/ (que no se versiona), si no se puede comprobar que la sustitución es completa.
- En pantalla no sale nunca ninguna respuesta, solo el comando y lo que ha tardado.
- La conexión es siempre a una IPv4 privada.
- verificar comprueba que las capturas versionadas no llevan un VIN real. Corre en CI.

Lo que devuelve el adaptador es entrada no confiable: se acota y se valida. Solo biblioteca estándar.
"""

from __future__ import annotations

import argparse
import datetime
import ipaddress
import json
import re
import select
import socket
import sys
import time
import unicodedata
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
CAPTURAS = RAIZ / "capturas"
BRUTAS = CAPTURAS / "brutas"

VERSION_FORMATO = 1
LONGITUD_MAXIMA = 8192

# Más largos que los de la app, para medir cuánto tardan de verdad los adaptadores lentos.
ESPERA_REINICIO = 10.0
ESPERA_AT = 5.0
ESPERA_BUSQUEDA = 40.0
ESPERA_PETICION = 10.0

COMANDOS_AT = {"ATZ", "ATE0", "ATL0", "ATS0", "ATH1", "ATSP0", "ATDPN", "ATI", "ATRV"}
# Servicio y número de bytes que lleva la petición, como ListaBlanca.permite en Swift.
SERVICIOS = {0x01: 2, 0x02: 3, 0x03: 1, 0x07: 1, 0x09: 2, 0x0A: 1}

# Caracteres de la cabecera con ATH1, según el número que devuelve ATDPN.
CABECERA = {"1": 6, "2": 6, "3": 6, "4": 6, "5": 6, "6": 3, "7": 8, "8": 3, "9": 8}
PROTOCOLOS_CAN = {"6", "7", "8", "9"}

PATRON_HEX = re.compile(r"[0-9A-F]+")
PATRON_ESTADO = re.compile(
    r"(?:\?|OK|SEARCHING\.*|NO DATA|UNABLE TO CONNECT|CAN ERROR|BUS ERROR|BUS BUSY|DATA ERROR|<?RX ERROR|"
    r"BUFFER FULL|STOPPED|LV RESET|ACT ALERT|LP ALERT|FB ERROR|ERR\d\d|BUS INIT:? ?\.*(?:OK|ERROR)?)"
)
PATRON_VIN = re.compile(r"[A-HJ-NPR-Z0-9]{17}")
PATRON_MATRICULA = re.compile(r"\b(?:\d{4}[ -]?[BCDFGHJKLMNPRSTVWXYZ]{3}|[A-Z]{1,2}[ -]?\d{4}[ -]?[A-Z]{1,2})\b")
MARCA_FICTICIA = "ZZZDEM"


class ErrorCaptura(Exception):
    """No se puede seguir. El mensaje es para el usuario y nunca lleva datos del coche."""


class NoAnonimizable(Exception):
    """No se puede asegurar que el VIN se ha quitado. El mensaje nunca lleva el contenido."""


# --- Lista blanca ------------------------------------------------------------------------------

def permitido(comando: str) -> bool:
    if comando in COMANDOS_AT:
        return True
    if len(comando) % 2 or not PATRON_HEX.fullmatch(comando):
        return False
    datos = bytes.fromhex(comando)
    return SERVICIOS.get(datos[0]) == len(datos)


# --- Conexión ----------------------------------------------------------------------------------

def direccion_privada(ip: str) -> str:
    try:
        direccion = ipaddress.IPv4Address(ip)
    except ValueError:
        raise ErrorCaptura("la IP no es válida") from None
    redes = ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")
    if not any(direccion in ipaddress.ip_network(red) for red in redes):
        raise ErrorCaptura("solo se admite una IPv4 privada, la del adaptador")
    return str(direccion)


class Adaptador:
    """Una petición en vuelo: no se envía nada hasta recibir el prompt de la anterior."""

    def __init__(self, conexion: socket.socket):
        self.conexion = conexion

    def enviar(self, comando: str, espera: float) -> dict:
        if not permitido(comando):
            raise ErrorCaptura(f"comando fuera de la lista blanca: {comando}")
        self._vaciar()
        inicio = time.monotonic()
        self.conexion.settimeout(espera)
        self.conexion.sendall(comando.encode("ascii") + b"\r")
        recibido = bytearray()
        completa = False
        while not completa and len(recibido) < LONGITUD_MAXIMA:
            restante = espera - (time.monotonic() - inicio)
            if restante <= 0:
                break
            self.conexion.settimeout(restante)
            try:
                trozo = self.conexion.recv(1024)
            except OSError:  # tiempo agotado o conexión perdida: se guarda lo que haya llegado
                break
            if not trozo:
                break
            recibido += trozo
            completa = b">" in trozo
        return {
            "comando": comando,
            # latin-1 conserva cada byte, también los 00 que cuela el ELM327.
            "respuesta": bytes(recibido[:LONGITUD_MAXIMA]).decode("latin-1"),
            "ms": round((time.monotonic() - inicio) * 1000),
            "completa": completa,
        }

    def _vaciar(self) -> None:
        """Descarta lo que quede de una respuesta anterior."""
        for _ in range(64):
            if not select.select([self.conexion], [], [], 0)[0] or not self.conexion.recv(1024):
                return


# --- Análisis de las respuestas ----------------------------------------------------------------

def lineas(respuesta: str, comando: str) -> list[list[int]]:
    """Posiciones, en la respuesta, de los caracteres con contenido de cada línea. Sin el eco."""
    resultado: list[list[int]] = []
    actual: list[int] = []
    for i, caracter in enumerate(respuesta + "\r"):
        if caracter in "\r\n>":
            if actual and not (not resultado and compacta(respuesta, actual) == comando):
                resultado.append(actual)
            actual = []
        elif caracter not in " \0":
            actual.append(i)
    return resultado


def compacta(respuesta: str, posiciones: list[int]) -> str:
    return "".join(respuesta[i] for i in posiciones).upper()


def es_estado(respuesta: str, posiciones: list[int]) -> bool:
    texto = respuesta[posiciones[0]:posiciones[-1] + 1].replace("\0", "").strip().upper()
    return PATRON_ESTADO.fullmatch(texto) is not None


def tiene(intercambio: dict, *mensajes: str) -> bool:
    texto = intercambio["respuesta"].upper()
    return any(m in texto for m in mensajes)


def pids_admitidos(intercambio: dict, base: int, cabecera: int) -> set[int]:
    """PID que admite alguna centralita, del mapa de bits de 01 00, 01 20..."""
    admitidos: set[int] = set()
    respuesta = intercambio["respuesta"]
    for posiciones in lineas(respuesta, intercambio["comando"]):
        encaje = re.search(f"41{base:02X}([0-9A-F]{{8}})", compacta(respuesta, posiciones)[cabecera:])
        if encaje:
            mapa = int(encaje.group(1), 16)
            admitidos |= {base + 1 + i for i in range(32) if mapa & (0x80000000 >> i)}
    return admitidos


# --- Secuencia ---------------------------------------------------------------------------------

def capturar(adaptador: Adaptador, informar=lambda _: None) -> tuple[list[dict], str | None, str | None]:
    """Los intercambios, el protocolo y, si se ha parado antes de acabar, el motivo."""
    intercambios: list[dict] = []

    def pedir(comando: str, espera: float = ESPERA_PETICION) -> dict:
        intercambio = adaptador.enviar(comando, espera)
        intercambios.append(intercambio)
        informar(intercambio)
        if not intercambio["completa"]:
            raise ErrorCaptura(f"el adaptador no ha terminado de contestar a {comando}")
        return intercambio

    protocolo: str | None = None
    try:
        pedir("ATZ", ESPERA_REINICIO)
        for comando in ("ATE0", "ATL0", "ATS0", "ATH1", "ATSP0"):
            contestado = pedir(comando, ESPERA_AT)
            if comando in ("ATE0", "ATH1", "ATSP0") and not tiene(contestado, "OK"):
                raise ErrorCaptura(f"el adaptador no admite {comando}, que la app necesita")
        pedir("ATI", ESPERA_AT)
        pedir("ATRV", ESPERA_AT)

        primera = pedir("0100", ESPERA_BUSQUEDA)
        if tiene(primera, "UNABLE TO CONNECT", "NO DATA"):
            raise ErrorCaptura("el adaptador no encuentra el coche: comprueba que el contacto está puesto")
        numero = pedir("ATDPN", ESPERA_AT)
        ultimas = [compacta(numero["respuesta"], p) for p in lineas(numero["respuesta"], "ATDPN")]
        if not ultimas or ultimas[-1][-1:] not in CABECERA or len(ultimas[-1]) > 2:
            raise ErrorCaptura("el coche usa un protocolo que no es de turismos, o el adaptador no lo dice")
        protocolo = ultimas[-1][-1]

        base, bloque = 0, pids_admitidos(primera, 0, CABECERA[protocolo])
        admitidos = set(bloque)
        while base < 0xE0 and base + 0x20 in bloque:
            base += 0x20
            bloque = pids_admitidos(pedir(f"01{base:02X}"), base, CABECERA[protocolo])
            admitidos |= bloque
        for pid in sorted(p for p in admitidos if p % 0x20):
            pedir(f"01{pid:02X}")
        for comando in ("03", "07", "0A"):
            pedir(comando)
        for pid in (0x00, 0x02, 0x04, 0x05, 0x0C, 0x0D):
            pedir(f"02{pid:02X}00")
        # Del servicio 09 solo el VIN: lo demás no lo usa la app.
        pedir("0900")
        pedir("0902")
    except ErrorCaptura as error:
        return intercambios, protocolo, str(error)
    except OSError:
        return intercambios, protocolo, "se ha perdido la conexión con el adaptador"
    return intercambios, protocolo, None


# --- Anonimización -----------------------------------------------------------------------------

def suma(datos: list[int]) -> int:
    return sum(datos) & 0xFF


def crc_j1850(datos: list[int]) -> int:
    crc = 0xFF
    for byte in datos:
        crc ^= byte
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1D) & 0xFF if crc & 0x80 else crc << 1
    return crc ^ 0xFF


def vin_ficticio(vin: str) -> str:
    """Conserva el fabricante (WMI), que no identifica al coche, e inventa el resto."""
    return vin[:3] + MARCA_FICTICIA + "00000001"


def sustituir_vin(respuesta: str, protocolo: str) -> tuple[str, set[str]]:
    """La respuesta a 09 02 con el VIN inventado, en el mismo formato, y los VIN que llevaba."""
    caracteres = list(respuesta)
    cabecera = CABECERA[protocolo]
    es_can = protocolo in PROTOCOLOS_CAN
    # Por centralita: posición en el mensaje, y dónde está ese byte en la respuesta.
    mensajes: dict[str, dict[int, tuple[int, int]]] = {}
    longitudes: dict[str, int] = {}
    clasicas: list[list[tuple[int, int]]] = []

    def valor(donde: tuple[int, int]) -> int:
        return int(caracteres[donde[0]] + caracteres[donde[1]], 16)

    def escribir(donde: tuple[int, int], byte: int) -> None:
        caracteres[donde[0]], caracteres[donde[1]] = f"{byte:02X}"

    for posiciones in lineas(respuesta, "0902"):
        texto = compacta(respuesta, posiciones)
        if not PATRON_HEX.fullmatch(texto):
            if es_estado(respuesta, posiciones):
                continue
            raise NoAnonimizable("hay una línea que no se entiende en la respuesta del VIN")
        resto = posiciones[cabecera:]
        if len(resto) < 4 or len(resto) % 2:
            raise NoAnonimizable("hay una línea incompleta en la respuesta del VIN")
        ecu = texto[:cabecera]
        octetos = list(zip(resto[::2], resto[1::2]))
        mensaje = mensajes.setdefault(ecu, {})
        if es_can:
            pci = valor(octetos[0])
            if pci >> 4 == 0 and valor(octetos[1]) == 0x7F:
                continue
            if pci >> 4 == 1 and len(octetos) > 2:
                longitudes[ecu] = (pci & 0x0F) << 8 | valor(octetos[1])
                base, utiles = 0, octetos[2:]
            elif pci >> 4 == 2 and pci & 0x0F:
                base, utiles = 6 + ((pci & 0x0F) - 1) * 7, octetos[1:]
            else:
                raise NoAnonimizable("la respuesta del VIN no tiene el formato esperado")
        else:
            utiles = octetos[:-1]
            if valor(utiles[0]) == 0x7F:
                continue
            if len(utiles) != 7 or [valor(o) for o in utiles[:2]] != [0x49, 0x02] or not 1 <= valor(utiles[2]) <= 5:
                raise NoAnonimizable("la respuesta del VIN no tiene el formato esperado")
            base, utiles = (valor(utiles[2]) - 1) * 4, utiles[3:]
            clasicas.append(list(zip(posiciones[::2], posiciones[1::2])))
        for i, donde in enumerate(utiles):
            if base + i in mensaje:
                raise NoAnonimizable("hay tramas repetidas en la respuesta del VIN")
            mensaje[base + i] = donde

    comprobaciones = []
    for linea in clasicas:
        original = [valor(o) for o in linea]
        metodo = next((m for m in (suma, crc_j1850) if m(original[:-1]) == original[-1]), None)
        if metodo is None:
            raise NoAnonimizable("no cuadra el byte de comprobación de la respuesta del VIN")
        comprobaciones.append(metodo)

    reales: set[str] = set()
    for ecu, mensaje in mensajes.items():
        if not mensaje:
            continue
        inicio, longitud = (3, longitudes.get(ecu, 0)) if es_can else (0, 20)
        if longitud < 17 or any(i not in mensaje for i in range(longitud)):
            raise NoAnonimizable("falta parte de la respuesta del VIN")
        if es_can and [valor(mensaje[0]), valor(mensaje[1])] != [0x49, 0x02]:
            raise NoAnonimizable("la respuesta del VIN no tiene el formato esperado")
        ocupados = [mensaje[i] for i in range(inicio, longitud) if valor(mensaje[i])]
        vin = "".join(chr(valor(o)) for o in ocupados).upper()
        if not PATRON_VIN.fullmatch(vin):
            raise NoAnonimizable("lo que devuelve el coche no parece un VIN")
        reales.add(vin)
        for donde, letra in zip(ocupados, vin_ficticio(vin)):
            escribir(donde, ord(letra))

    for linea, metodo in zip(clasicas, comprobaciones):
        escribir(linea[-1], metodo([valor(o) for o in linea[:-1]]))
    return "".join(caracteres), reales


def quedan_restos(respuesta: str, comando: str, vin: str) -> bool:
    """Busca cuatro caracteres seguidos del VIN real, fuera del fabricante, en cualquier línea."""
    ficticio = vin_ficticio(vin)
    ventanas = {vin[i:i + 4] for i in range(3, 14)}
    ventanas = {v for v in ventanas if v not in ficticio}
    for posiciones in lineas(respuesta, comando):
        texto = compacta(respuesta, posiciones)
        en_hex = PATRON_HEX.fullmatch(texto) is not None
        if any((v.encode("ascii").hex().upper() if en_hex else v) in texto for v in ventanas):
            return True
    return False


def anonimizar(captura: dict) -> dict:
    """Copia de la captura sin el VIN real. NoAnonimizable si no se puede asegurar."""
    protocolo = captura["protocolo"]
    reales: set[str] = set()
    intercambios = []
    for intercambio in captura["intercambios"]:
        nuevo = dict(intercambio)
        if intercambio["comando"] == "0902":
            if protocolo not in CABECERA:
                raise NoAnonimizable("no se sabe el protocolo del coche")
            nuevo["respuesta"], encontrados = sustituir_vin(intercambio["respuesta"], protocolo)
            reales |= encontrados
        intercambios.append(nuevo)
    for vin in reales:
        if any(quedan_restos(i["respuesta"], i["comando"], vin) for i in intercambios):
            raise NoAnonimizable("queda parte del VIN en otra respuesta")
    return {**captura, "vin": "ficticio" if reales else "sin VIN", "intercambios": intercambios}


def fallo_de_versionada(captura: dict) -> str | None:
    """Por qué una captura no se puede versionar. Nil si está bien."""
    try:
        if captura["version"] != VERSION_FORMATO:
            return "versión de formato desconocida"
        if captura["vin"] not in ("ficticio", "sin VIN"):
            return "no está anonimizada"
        if anonimizar(captura) != captura:
            return "lleva un VIN que no es el inventado"
        if not all(permitido(i["comando"]) for i in captura["intercambios"]):
            return "tiene un comando fuera de la lista blanca"
        comprobar_descripcion(captura["coche"])
        comprobar_descripcion(captura["adaptador"])
    except (NoAnonimizable, ErrorCaptura) as error:
        return str(error)
    except (KeyError, TypeError, AttributeError, IndexError, ValueError):
        return "no tiene el formato de una captura"
    return None


# --- Archivos ----------------------------------------------------------------------------------

def comprobar_descripcion(texto: str) -> str:
    mayusculas = texto.upper()
    if not texto.strip() or len(texto) > 80:
        raise ErrorCaptura("la descripción tiene que tener entre 1 y 80 caracteres")
    if PATRON_MATRICULA.search(mayusculas) or PATRON_VIN.search(mayusculas):
        raise ErrorCaptura("la descripción parece llevar una matrícula o un VIN: pon solo marca, modelo, motor y año")
    return texto.strip()


def nombre_archivo(captura: dict) -> str:
    texto = unicodedata.normalize("NFKD", f"{captura['coche']} {captura['adaptador']}")
    texto = texto.encode("ascii", "ignore").decode("ascii").lower()
    return f"{captura['fecha']}-{re.sub(r'[^a-z0-9]+', '-', texto).strip('-')}"


def escribir(carpeta: Path, nombre: str, captura: dict) -> Path:
    carpeta.mkdir(parents=True, exist_ok=True)
    for sufijo in ("", *(f"-{n}" for n in range(2, 100))):
        ruta = carpeta / f"{nombre}{sufijo}.json"
        try:
            with ruta.open("x", encoding="utf-8", newline="\n") as archivo:
                json.dump(captura, archivo, ensure_ascii=True, indent=1)
                archivo.write("\n")
            return ruta
        except FileExistsError:
            continue
    raise ErrorCaptura("hay demasiadas capturas con el mismo nombre")


def guardar(captura: dict, versionadas: Path = CAPTURAS, brutas: Path = BRUTAS) -> tuple[Path, str | None]:
    """Guarda la captura anonimizada o, si no se puede, la bruta y el motivo."""
    nombre = nombre_archivo(captura)
    try:
        return escribir(versionadas, nombre, anonimizar(captura)), None
    except NoAnonimizable as error:
        return escribir(brutas, nombre, captura), str(error)


# --- Órdenes -----------------------------------------------------------------------------------

def orden_capturar(argumentos: argparse.Namespace) -> int:
    coche = comprobar_descripcion(argumentos.coche)
    nombre_adaptador = comprobar_descripcion(argumentos.adaptador)
    ip = direccion_privada(argumentos.ip)
    if not 1 <= argumentos.puerto <= 65535:
        raise ErrorCaptura("el puerto no es válido")
    try:
        conexion = socket.create_connection((ip, argumentos.puerto), timeout=10)
    except OSError:
        raise ErrorCaptura("el adaptador no contesta: comprueba que el PC está en su red Wi-Fi") from None
    with conexion:
        intercambios, protocolo, motivo = capturar(
            Adaptador(conexion), lambda i: print(f"  {i['comando']}: {i['ms']} ms")
        )
    captura = {
        "version": VERSION_FORMATO,
        "fecha": datetime.date.today().isoformat(),
        "coche": coche,
        "adaptador": nombre_adaptador,
        "protocolo": protocolo,
        "vin": "real",
        "parada": motivo,
        "intercambios": intercambios,
    }
    ruta, sin_anonimizar = guardar(captura)
    print(f"Guardada en {ruta.relative_to(RAIZ).as_posix()}")
    if motivo:
        print(f"Se ha parado antes de acabar: {motivo}.")
    if sin_anonimizar:
        print(f"Puede llevar el VIN real y no se versiona: {sin_anonimizar}.")
    return 1 if motivo or sin_anonimizar else 0


def leer(ruta: Path) -> dict:
    try:
        captura = json.loads(ruta.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        raise ErrorCaptura(f"no se puede leer {ruta.name}") from None
    if not isinstance(captura, dict):
        raise ErrorCaptura(f"{ruta.name} no es una captura")
    return captura


def orden_anonimizar(argumentos: argparse.Namespace) -> int:
    captura = leer(argumentos.archivo)
    try:
        ruta = escribir(CAPTURAS, nombre_archivo(captura), anonimizar(captura))
    except NoAnonimizable as error:
        raise ErrorCaptura(f"sigue sin poderse anonimizar: {error}") from None
    except (KeyError, TypeError):
        raise ErrorCaptura(f"{argumentos.archivo.name} no es una captura") from None
    print(f"Guardada en {ruta.relative_to(RAIZ).as_posix()}. Borra la bruta cuando la hayas revisado.")
    return 0


def orden_verificar(_: argparse.Namespace) -> int:
    archivos = sorted(CAPTURAS.glob("*.json"))
    fallos = [f"{a.name}: {f}" for a in archivos if (f := fallo_de_versionada(leer(a)))]
    if fallos:
        print("capturar_coche verificar: FALLA")
        for fallo in fallos:
            print(f"  {fallo}")
        return 1
    print(f"capturar_coche verificar: correcto ({len(archivos)} capturas)")
    return 0


def main() -> int:
    analizador = argparse.ArgumentParser(description="Captura respuestas de coches reales por Wi-Fi, solo lectura.")
    ordenes = analizador.add_subparsers(required=True)
    nueva = ordenes.add_parser("capturar", help="leer el coche y guardar la captura sin el VIN")
    nueva.add_argument("--coche", required=True, help="marca, modelo, motor y año; nunca la matrícula")
    nueva.add_argument("--adaptador", required=True, help="marca y modelo del adaptador")
    nueva.add_argument("--ip", default="192.168.0.10")
    nueva.add_argument("--puerto", type=int, default=35000)
    nueva.set_defaults(orden=orden_capturar)
    pendiente = ordenes.add_parser("anonimizar", help="volver a intentarlo con una captura bruta")
    pendiente.add_argument("archivo", type=Path)
    pendiente.set_defaults(orden=orden_anonimizar)
    ordenes.add_parser("verificar", help="comprobar las capturas versionadas").set_defaults(orden=orden_verificar)
    argumentos = analizador.parse_args()
    try:
        return argumentos.orden(argumentos)
    except ErrorCaptura as error:
        print(f"capturar_coche: {error}")
        return 1


if __name__ == "__main__":
    sys.exit(main())
