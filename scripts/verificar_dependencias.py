"""Comprueba que no entra ninguna dependencia con red, analítica o telemetría sin revisar.

Falla (código 1) si:
1. Un Package.resolved trae un paquete que no está en docs/dependencias-permitidas.json, o con otra
   URL, versión o revisión.
2. Algún paquete, resuelto o declarado en un Package.swift, coincide con la lista negra (firebase,
   sentry, revenuecat...).
3. Con --checkouts DIR (carpeta de checkouts de SwiftPM): una dependencia contiene archivos con API de
   red que no están en docs/red-dependencias-referencia.json. La referencia se regenera con
   --actualizar-referencia, después de revisar a mano los archivos nuevos.

Uso (desde la raíz; solo biblioteca estándar):
  python -I scripts/verificar_dependencias.py [--resolved RUTA ...] [--checkouts DIR] [--actualizar-referencia]
Sin --resolved busca todos los Package.resolved del repositorio, incluido el del .xcodeproj generado.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
LISTA = RAIZ / "docs" / "dependencias-permitidas.json"
REFERENCIA_RED = RAIZ / "docs" / "red-dependencias-referencia.json"

PATRON_RED = re.compile(
    r"\bURLSession\b|^\s*import\s+Network\b|\bNWConnection\b|\bCFNetwork\b|\bWKWebView\b|\bgetaddrinfo\b|\bsocket\(",
    re.MULTILINE,
)
EXTENSIONES_CODIGO = {".swift", ".m", ".mm", ".c", ".cc", ".cpp", ".h", ".hpp"}
PATRON_PAQUETE_URL = re.compile(r"\.package\s*\(\s*url:\s*\"([^\"]+)\"")


def normalizar_url(url: str) -> str:
    url = url.strip().lower()
    if url.endswith(".git"):
        url = url[:-4]
    return url.rstrip("/")


def tokens(texto: str) -> list[str]:
    return [t for t in re.split(r"[^a-z0-9]+", texto.lower()) if t]


def en_lista_negra(nombre: str, lista_negra: list[str]) -> str | None:
    """Coincide si los tokens del término aparecen seguidos entre los tokens del nombre."""
    toks = tokens(nombre)
    for termino in lista_negra:
        t = tokens(termino)
        for i in range(len(toks) - len(t) + 1):
            if toks[i : i + len(t)] == t:
                return termino
    return None


def buscar_resolved() -> list[Path]:
    rutas = []
    for ruta in RAIZ.rglob("Package.resolved"):
        partes = set(ruta.relative_to(RAIZ).parts)
        if ".build" in partes or "DerivedData" in partes:
            continue
        rutas.append(ruta)
    return sorted(rutas)


def revisar_resolved(ruta: Path, permitidas: dict[str, dict], lista_negra: list[str], fallos: list[str], avisos: list[str]) -> int:
    datos = json.loads(ruta.read_text(encoding="utf-8"))
    pins = datos.get("pins") or datos.get("object", {}).get("pins", [])
    relativo = ruta.relative_to(RAIZ).as_posix() if ruta.is_relative_to(RAIZ) else str(ruta)
    for pin in pins:
        identidad = (pin.get("identity") or pin.get("package") or "").lower()
        url = normalizar_url(pin.get("location") or pin.get("repositoryURL") or "")
        estado = pin.get("state", {})
        version, revision = estado.get("version"), estado.get("revision")
        termino = en_lista_negra(identidad, lista_negra) or en_lista_negra(url, lista_negra)
        if termino:
            fallos.append(f"{relativo}: {identidad} coincide con la lista negra ({termino})")
        permitida = permitidas.get(identidad)
        if permitida is None:
            fallos.append(f"{relativo}: {identidad} ({url}) no está en docs/dependencias-permitidas.json")
            continue
        if normalizar_url(permitida["url"]) != url:
            fallos.append(f"{relativo}: {identidad} viene de {url}, se esperaba {permitida['url']}")
        if permitida.get("version") != version:
            fallos.append(f"{relativo}: {identidad} está en {version}, la permitida es {permitida.get('version')}")
        if permitida.get("revision") is None:
            avisos.append(f"{identidad}: fija la revisión {revision} en docs/dependencias-permitidas.json")
        elif permitida["revision"] != revision:
            fallos.append(f"{relativo}: {identidad} tiene la revisión {revision}, la permitida es {permitida['revision']}")
    return len(pins)


def revisar_package_swift(lista_negra: list[str], permitidas: dict[str, dict], fallos: list[str]) -> None:
    urls_permitidas = {normalizar_url(p["url"]) for p in permitidas.values()}
    for ruta in sorted(RAIZ.rglob("Package.swift")):
        if ".build" in ruta.parts:
            continue
        for url in PATRON_PAQUETE_URL.findall(ruta.read_text(encoding="utf-8")):
            relativo = ruta.relative_to(RAIZ).as_posix()
            termino = en_lista_negra(url, lista_negra)
            if termino:
                fallos.append(f"{relativo}: {url} coincide con la lista negra ({termino})")
            if normalizar_url(url) not in urls_permitidas:
                fallos.append(f"{relativo}: {url} no está en docs/dependencias-permitidas.json")


def archivos_con_red(checkouts: Path) -> dict[str, list[str]]:
    resultado: dict[str, list[str]] = {}
    for paquete in sorted(p for p in checkouts.iterdir() if p.is_dir()):
        encontrados = []
        for archivo in paquete.rglob("*"):
            if archivo.suffix not in EXTENSIONES_CODIGO or not archivo.is_file():
                continue
            partes = {p.lower() for p in archivo.relative_to(paquete).parts}
            if partes & {"tests", "test", "examples", "example", ".build"}:
                continue
            try:
                texto = archivo.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue
            if PATRON_RED.search(texto):
                encontrados.append(archivo.relative_to(paquete).as_posix())
        resultado[paquete.name.lower()] = sorted(encontrados)
    return resultado


def revisar_red(checkouts: Path, actualizar: bool, fallos: list[str], avisos: list[str]) -> None:
    actual = archivos_con_red(checkouts)
    if actualizar:
        REFERENCIA_RED.write_text(json.dumps(actual, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        avisos.append(f"referencia de red regenerada en {REFERENCIA_RED.relative_to(RAIZ).as_posix()}: revisa el diff")
        return
    referencia = json.loads(REFERENCIA_RED.read_text(encoding="utf-8")) if REFERENCIA_RED.exists() else {}
    for paquete, archivos in actual.items():
        nuevos = sorted(set(archivos) - set(referencia.get(paquete, [])))
        for archivo in nuevos:
            fallos.append(f"dependencia {paquete}: archivo con API de red sin revisar: {archivo}")


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--resolved", type=Path, nargs="*")
    p.add_argument("--checkouts", type=Path)
    p.add_argument("--actualizar-referencia", action="store_true")
    a = p.parse_args()

    lista = json.loads(LISTA.read_text(encoding="utf-8"))
    permitidas = {d["identidad"].lower(): d for d in lista["permitidas"]}
    lista_negra = lista["listaNegra"]
    fallos: list[str] = []
    avisos: list[str] = []

    for identidad in permitidas:
        termino = en_lista_negra(identidad, lista_negra)
        if termino:
            fallos.append(f"docs/dependencias-permitidas.json: {identidad} está en la lista negra ({termino})")

    revisar_package_swift(lista_negra, permitidas, fallos)
    rutas = a.resolved if a.resolved else buscar_resolved()
    total = sum(revisar_resolved(r, permitidas, lista_negra, fallos, avisos) for r in rutas)
    if a.checkouts:
        revisar_red(a.checkouts, a.actualizar_referencia, fallos, avisos)

    for aviso in avisos:
        print(f"  aviso: {aviso}")
    if fallos:
        print("verificar_dependencias: FALLA")
        for f in fallos:
            print(f"  {f}")
        return 1
    print(f"verificar_dependencias: correcto ({len(rutas)} Package.resolved, {total} paquetes resueltos)")
    for ruta in rutas:
        print(f"  revisado: {ruta.relative_to(RAIZ).as_posix() if ruta.is_relative_to(RAIZ) else ruta}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
