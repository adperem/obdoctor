"""Comprueba las fichas en español contra los datos importados de OBDex (ADR-0024).

- Cada ficha es válida: campos, longitudes, valores permitidos y combinaciones coherentes de gravedad
  y conducción.
- Cada ficha sale del commit de OBDex importado y de un texto de origen que no ha cambiado (huella de
  title.en y description.en). Si cambia al subir de commit, hay que releer la ficha y actualizar la huella.
- Una ficha solo cuenta como revisada con quién y cuándo. La app solo muestra la gravedad y el
  "¿puedo conducir?" de las revisadas.
- Sin flechas, URL ni caracteres de control en los textos.

Solo biblioteca estándar. Uso: python -I scripts/verificar_conocimiento.py
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
RECURSOS = RAIZ / "Packages" / "Conocimiento" / "Sources" / "Conocimiento" / "Recursos"
IMPORTADOR = RAIZ / "scripts" / "importar_obdex.py"

PATRON_CODIGO = re.compile(r"^[PCBU][0-3][0-9A-F]{3}$")
PATRON_FECHA = re.compile(r"^\d{4}-\d{2}-\d{2}$")
PATRON_HUELLA = re.compile(r"^[0-9a-f]{16}$")
PATRON_PROHIBIDO = re.compile(r"->|<-|=>|[←-⇿⟰-⟿⤀-⥿]|https?://|[\x00-\x1F]")

GRAVEDADES = ("baja", "media", "alta", "critica")
CONDUCCIONES = ("puedes_seguir", "con_precaucion", "solo_al_taller", "para_ya")
CAMPOS = {"codigo", "titulo", "resumen", "gravedad", "conduccion", "causas", "que_revisar",
          "para_el_taller", "revision", "origen"}
LIMITES = {"titulo": 90, "resumen": 600, "para_el_taller": 250}
MAX_ELEMENTO = 160


def texto(valor, campo: str, codigo: str, fallos: list[str], maximo: int) -> None:
    if not isinstance(valor, str) or not valor.strip():
        fallos.append(f"{codigo}: {campo} vacío o no es texto")
        return
    if len(valor) > maximo:
        fallos.append(f"{codigo}: {campo} pasa de {maximo} caracteres")
    if valor != valor.strip():
        fallos.append(f"{codigo}: {campo} con espacios al principio o al final")
    if PATRON_PROHIBIDO.search(valor):
        fallos.append(f"{codigo}: {campo} con flechas, URL o caracteres de control")


def lista(valor, campo: str, codigo: str, fallos: list[str], minimo: int, maximo: int) -> None:
    if not isinstance(valor, list) or not (minimo <= len(valor) <= maximo):
        fallos.append(f"{codigo}: {campo} debe tener entre {minimo} y {maximo} elementos")
        return
    for elemento in valor:
        texto(elemento, campo, codigo, fallos, MAX_ELEMENTO)
    if len(set(valor)) != len(valor):
        fallos.append(f"{codigo}: {campo} con elementos repetidos")


def revisar_ficha(ficha, obdex: dict, commit: str, fallos: list[str]) -> bool:
    if not isinstance(ficha, dict):
        fallos.append("ficha que no es un objeto")
        return False
    codigo = ficha.get("codigo")
    if not isinstance(codigo, str) or not PATRON_CODIGO.match(codigo):
        fallos.append(f"código no válido: {codigo!r}")
        return False
    if set(ficha) != CAMPOS:
        fallos.append(f"{codigo}: campos distintos de los esperados: {sorted(set(ficha) ^ CAMPOS)}")

    for campo, maximo in LIMITES.items():
        texto(ficha.get(campo), campo, codigo, fallos, maximo)
    lista(ficha.get("causas"), "causas", codigo, fallos, 1, 8)
    lista(ficha.get("que_revisar"), "que_revisar", codigo, fallos, 1, 6)

    gravedad, conduccion = ficha.get("gravedad"), ficha.get("conduccion")
    if gravedad not in GRAVEDADES:
        fallos.append(f"{codigo}: gravedad no válida {gravedad!r}")
    if conduccion not in CONDUCCIONES:
        fallos.append(f"{codigo}: conducción no válida {conduccion!r}")
    if conduccion == "puedes_seguir" and gravedad != "baja":
        fallos.append(f"{codigo}: 'puedes seguir' solo con gravedad baja")
    if conduccion == "para_ya" and gravedad not in ("alta", "critica"):
        fallos.append(f"{codigo}: 'para ya' solo con gravedad alta o crítica")
    if gravedad == "critica" and conduccion not in ("solo_al_taller", "para_ya"):
        fallos.append(f"{codigo}: una gravedad crítica no admite seguir conduciendo")

    revision = ficha.get("revision")
    if revision is not None:
        if (not isinstance(revision, dict) or set(revision) != {"por", "fecha"}
                or not isinstance(revision.get("por"), str) or not revision["por"].strip()
                or not isinstance(revision.get("fecha"), str) or not PATRON_FECHA.match(revision["fecha"])):
            fallos.append(f"{codigo}: revision debe ser null o {{por, fecha AAAA-MM-DD}}")

    origen = ficha.get("origen")
    if not isinstance(origen, dict) or set(origen) != {"commit", "huella"}:
        fallos.append(f"{codigo}: origen debe tener commit y huella")
        return True
    if origen.get("commit") != commit:
        fallos.append(f"{codigo}: la ficha sale del commit {origen.get('commit')} y OBDex está en {commit}")
    if not isinstance(origen.get("huella"), str) or not PATRON_HUELLA.match(origen["huella"]):
        fallos.append(f"{codigo}: huella no válida")
    elif codigo not in obdex:
        fallos.append(f"{codigo}: no está en los datos de OBDex")
    elif obdex[codigo]["huella"] != origen["huella"]:
        fallos.append(f"{codigo}: el texto de origen en OBDex ha cambiado: relee la ficha y actualiza la huella a {obdex[codigo]['huella']}")
    return True


def main() -> int:
    fallos: list[str] = []
    datos_obdex = json.loads((RECURSOS / "obdex.json").read_text(encoding="utf-8"))
    commit = datos_obdex["origen"]["commit"]
    fijado = re.search(r'^COMMIT_OBDEX = "([0-9a-f]{40})"$', IMPORTADOR.read_text(encoding="utf-8"), re.MULTILINE)
    if not fijado or fijado.group(1) != commit:
        fallos.append("obdex.json no sale del commit fijado en importar_obdex.py: vuelve a importar")
    if datos_obdex["origen"].get("licencia") != "CC0-1.0":
        fallos.append("obdex.json: la licencia no es CC0-1.0")
    obdex = {c["codigo"]: c for c in datos_obdex["codigos"]}
    if len(obdex) != len(datos_obdex["codigos"]):
        fallos.append("obdex.json: códigos repetidos")

    datos = json.loads((RECURSOS / "fichas-es.json").read_text(encoding="utf-8"))
    if datos.get("version") != 1 or not isinstance(datos.get("fichas"), list):
        fallos.append("fichas-es.json: se esperaba version 1 y una lista de fichas")
        datos["fichas"] = []
    vistos: set[str] = set()
    codigos: list[str] = []
    for ficha in datos["fichas"]:
        if revisar_ficha(ficha, obdex, commit, fallos):
            codigo = ficha["codigo"]
            if codigo in vistos:
                fallos.append(f"{codigo}: ficha repetida")
            vistos.add(codigo)
            codigos.append(codigo)
    if codigos != sorted(codigos):
        fallos.append("fichas-es.json: las fichas deben ir ordenadas por código")

    if fallos:
        print("verificar_conocimiento: FALLA")
        for fallo in fallos:
            print(f"  {fallo}")
        return 1
    revisadas = sum(1 for f in datos["fichas"] if f.get("revision"))
    print(f"verificar_conocimiento: correcto ({len(codigos)} fichas, {revisadas} revisadas; {len(obdex)} códigos de OBDex en {commit[:7]})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
