"""Comprueba que el código de la app no sale a internet, no tiene telemetría ni logs con contenido.

La única red permitida es la local, hacia el adaptador OBD-II Wi-Fi (ADR-0017 adaptado). Falla (código 1)
si encuentra en el código de producción:
- API de red que puede salir a internet (URLSession, WebKit, CloudKit...) en cualquier archivo.
- El framework Network fuera de los archivos de scripts/red-local-permitida.txt, o servidores y
  descubrimiento (NWListener, NWBrowser) en cualquier archivo.
- Un host en NWEndpoint.Host que no sea una IPv4 privada (10/8, 172.16/12, 192.168/16).
- URL literales http(s) que no estén en scripts/urls-permitidas.txt.
- print, debugPrint, NSLog, dump u os_log con privacy .public.
- Excepciones de ATS, permiso de seguimiento, Bonjour, documentos expuestos o modos de fondo no
  justificados en Info.plist. bluetooth-central sí está justificado (ADR-0019).
- Un PrivacyInfo.xcprivacy que declare seguimiento o datos recopilados.

Uso: python -I scripts/verificar_codigo.py   (desde la raíz del repositorio; solo biblioteca estándar)
"""

from __future__ import annotations

import ipaddress
import plistlib
import re
import sys
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
APP = "Obdoctor"

# Código que se compila dentro de la app: la app y las fuentes de todos los paquetes locales.
# Los tests quedan fuera.
CARPETAS_PRODUCCION = [APP, *sorted(p.relative_to(RAIZ).as_posix() for p in (RAIZ / "Packages").glob("*/Sources"))]

# Prohibidas en cualquier archivo de producción.
PATRONES_RED = {
    "URLSession o URLRequest": r"\bURLSession\b|\bURLRequest\b|\bURLSessionWebSocketTask\b",
    "servidor o descubrimiento de red": r"\bNWListener\b|\bNWBrowser\b|\bNetService\b|\bDNSServiceRegister\b",
    "WebKit o Safari": r"^\s*import\s+(WebKit|SafariServices)\b|\bWKWebView\b|\bSFSafariViewController\b",
    "CFNetwork o sockets": r"\bCFNetwork\b|\bCFStreamCreatePairWithSocket|\bCFSocket\b|\bgetaddrinfo\b|\bsocket\(",
    "CloudKit o iCloud": r"^\s*import\s+CloudKit\b|\bCKContainer\b|\bNSUbiquitousKeyValueStore\b|\bubiquityIdentityToken\b",
    "Multipeer": r"^\s*import\s+MultipeerConnectivity\b",
    "Spotlight o Handoff": r"^\s*import\s+CoreSpotlight\b|\bNSUserActivity\b|\bCSSearchableItem\b",
    "notificaciones remotas": r"\bregisterForRemoteNotifications\b",
    "seguimiento publicitario": r"^\s*import\s+(AppTrackingTransparency|AdSupport|AdServices)\b|\bASIdentifierManager\b",
}

# Permitidas solo en los archivos de scripts/red-local-permitida.txt (transporte Wi-Fi hacia el adaptador).
PATRON_RED_LOCAL = re.compile(r"^\s*import\s+Network\b|\bNWConnection\b|\bNWPathMonitor\b|\bNWEndpoint\b", re.MULTILINE)
PATRON_HOST = re.compile(r"NWEndpoint\.Host\(\s*\"([^\"]*)\"")

PATRONES_LOG = {
    "print": r"(?<![\w.])print\(",
    "debugPrint": r"\bdebugPrint\(",
    "dump": r"(?<![\w.])dump\(",
    "NSLog": r"\bNSLog\(",
    "privacy .public": r"privacy:\s*\.public\b",
}

PATRON_URL = re.compile(r"https?://[^\s\"')<>]+")

CLAVES_PROHIBIDAS = ("NSAppTransportSecurity", "NSUserTrackingUsageDescription", "NSBonjourServices")
MODOS_FONDO_PROHIBIDOS = {"remote-notification", "fetch", "location", "bluetooth-peripheral", "audio", "voip", "processing"}


def leer_lista(nombre: str) -> set[str]:
    ruta = RAIZ / "scripts" / nombre
    if not ruta.exists():
        return set()
    return {
        linea.strip()
        for linea in ruta.read_text(encoding="utf-8").splitlines()
        if linea.strip() and not linea.lstrip().startswith("#")
    }


def archivos_swift() -> list[Path]:
    archivos: list[Path] = []
    for carpeta in CARPETAS_PRODUCCION:
        base = RAIZ / carpeta
        if base.is_dir():
            archivos.extend(sorted(base.rglob("*.swift")))
    return archivos


def host_privado(host: str) -> bool:
    try:
        ip = ipaddress.ip_address(host)
    except ValueError:
        return False
    redes = (ipaddress.ip_network("10.0.0.0/8"), ipaddress.ip_network("172.16.0.0/12"), ipaddress.ip_network("192.168.0.0/16"))
    return ip.version == 4 and any(ip in red for red in redes)


def revisar_swift(fallos: list[str]) -> int:
    archivos = archivos_swift()
    urls = leer_lista("urls-permitidas.txt")
    red_local = leer_lista("red-local-permitida.txt")
    for ruta in sorted(red_local):
        if not (RAIZ / ruta).is_file():
            fallos.append(f"scripts/red-local-permitida.txt: {ruta} no existe")
    red = {nombre: re.compile(p, re.MULTILINE) for nombre, p in PATRONES_RED.items()}
    log = {nombre: re.compile(p) for nombre, p in PATRONES_LOG.items()}
    for archivo in archivos:
        relativo = archivo.relative_to(RAIZ).as_posix()
        permite_red_local = relativo in red_local
        for n, linea in enumerate(archivo.read_text(encoding="utf-8").splitlines(), start=1):
            for nombre, patron in red.items():
                if patron.search(linea):
                    fallos.append(f"{relativo}:{n}: API de red prohibida ({nombre})")
            if PATRON_RED_LOCAL.search(linea) and not permite_red_local:
                fallos.append(f"{relativo}:{n}: framework Network fuera de scripts/red-local-permitida.txt")
            for host in PATRON_HOST.findall(linea):
                if not host_privado(host):
                    fallos.append(f"{relativo}:{n}: host no permitido ({host}): solo IPv4 privadas")
            for nombre, patron in log.items():
                if patron.search(linea):
                    fallos.append(f"{relativo}:{n}: log prohibido ({nombre})")
            for url in PATRON_URL.findall(linea):
                if url not in urls:
                    fallos.append(f"{relativo}:{n}: URL literal no permitida: {url}")
    return len(archivos)


def revisar_info_plist(fallos: list[str]) -> None:
    ruta = RAIZ / APP / "Resources" / "Info.plist"
    if not ruta.exists():
        fallos.append(f"falta {APP}/Resources/Info.plist")
        return
    datos = plistlib.loads(ruta.read_bytes())
    for clave in CLAVES_PROHIBIDAS:
        if clave in datos:
            fallos.append(f"Info.plist: clave prohibida {clave}")
    if datos.get("UIFileSharingEnabled", False):
        fallos.append("Info.plist: UIFileSharingEnabled expone los documentos en Archivos")
    if datos.get("LSSupportsOpeningDocumentsInPlace", False):
        fallos.append("Info.plist: LSSupportsOpeningDocumentsInPlace expone los documentos en Archivos")
    prohibidos = set(datos.get("UIBackgroundModes", [])) & MODOS_FONDO_PROHIBIDOS
    if prohibidos:
        fallos.append(f"Info.plist: modos de fondo no justificados: {sorted(prohibidos)}")
    if "NSLocalNetworkUsageDescription" in datos and not leer_lista("red-local-permitida.txt"):
        fallos.append("Info.plist: NSLocalNetworkUsageDescription sin ningún archivo en scripts/red-local-permitida.txt")


def revisar_privacy_manifest(fallos: list[str]) -> None:
    ruta = RAIZ / APP / "Resources" / "PrivacyInfo.xcprivacy"
    if not ruta.exists():
        fallos.append(f"falta {APP}/Resources/PrivacyInfo.xcprivacy")
        return
    datos = plistlib.loads(ruta.read_bytes())
    if datos.get("NSPrivacyTracking") is not False:
        fallos.append("PrivacyInfo: NSPrivacyTracking debe ser false")
    if datos.get("NSPrivacyTrackingDomains"):
        fallos.append("PrivacyInfo: no puede haber dominios de seguimiento")
    if datos.get("NSPrivacyCollectedDataTypes"):
        fallos.append("PrivacyInfo: la app no recopila datos; NSPrivacyCollectedDataTypes debe estar vacío")


def main() -> int:
    fallos: list[str] = []
    revisados = revisar_swift(fallos)
    revisar_info_plist(fallos)
    revisar_privacy_manifest(fallos)
    if fallos:
        print("verificar_codigo: FALLA")
        for f in fallos:
            print(f"  {f}")
        return 1
    print(f"verificar_codigo: correcto ({revisados} archivos Swift de producción revisados)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
