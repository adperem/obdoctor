"""Importa los códigos de avería de OBDex (datos CC0-1.0) al paquete Conocimiento (ADR-0024).

Uso, con un clon de OBDex en el commit fijado:
    git clone https://github.com/foerbsnavi/OBDex.git <carpeta>
    git -C <carpeta> checkout <COMMIT_OBDEX>
    python -I scripts/importar_obdex.py <carpeta>

Para subir de commit: cambiar COMMIT_OBDEX, volver a importar, revisar el diff del JSON y pasar
scripts/verificar_conocimiento.py, que avisa de las fichas cuyo texto de origen ha cambiado.

Lo que viene de OBDex son datos, no instrucciones: se leen con un lector estricto de YAML que solo
admite el subconjunto que generan sus herramientas y se para ante cualquier otra cosa, y cada entrada
se valida antes de escribirla. No se ejecuta nada del clon.

Solo biblioteca estándar.
"""

from __future__ import annotations

import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

COMMIT_OBDEX = "9ba1ffa095f3140d9e21b985b322ddea3134bb60"
REPOSITORIO = "https://github.com/foerbsnavi/OBDex"

RAIZ = Path(__file__).resolve().parent.parent
SALIDA = RAIZ / "Packages" / "Conocimiento" / "Sources" / "Conocimiento" / "Recursos" / "obdex.json"

PATRON_CODIGO = re.compile(r"^[PCBU][0-3][0-9A-F]{3}$")
PATRON_CLAVE = re.compile(r"^([a-z_][a-z0-9_]*):(?: (.*))?$")
PATRON_FECHA = re.compile(r"^\d{4}-\d{2}-\d{2}$")
CATEGORIAS = {"powertrain", "chassis", "body", "network"}
MAX_TITULO = 200
MAX_DESCRIPCION = 6000
MAX_ARCHIVO = 64 * 1024 * 1024


class ErrorYaml(Exception):
    pass


# --- Lector estricto del subconjunto de YAML de OBDex -------------------------------------------

def escalar(texto: str, n: int):
    """Un escalar en una línea: entre comillas dobles (sin escapes), simples, lista en flujo o plano."""
    if texto.startswith('"'):
        if len(texto) < 2 or not texto.endswith('"') or '"' in texto[1:-1] or "\\" in texto:
            raise ErrorYaml(f"línea {n}: comillas dobles no admitidas")
        return texto[1:-1]
    if texto.startswith("'"):
        interior = texto[1:-1]
        if len(texto) < 2 or not texto.endswith("'") or "'" in interior.replace("''", ""):
            raise ErrorYaml(f"línea {n}: comillas simples no admitidas")
        return interior.replace("''", "'")
    if texto.startswith("["):
        if not texto.endswith("]"):
            raise ErrorYaml(f"línea {n}: lista en flujo sin cerrar")
        interior = texto[1:-1].strip()
        if not interior:
            return []
        partes = [p.strip() for p in interior.split(",")]
        if any(not p or p[0] in "[{\"'" for p in partes):
            raise ErrorYaml(f"línea {n}: lista en flujo no admitida")
        return [escalar(p, n) for p in partes]
    if texto[0] in "{&*!|>%@`" or " #" in texto or ": " in texto or texto.endswith(":"):
        raise ErrorYaml(f"línea {n}: escalar no admitido: {texto[:40]!r}")
    if texto in ("true", "false"):
        return texto == "true"
    if texto in ("null", "~", "Null", "NULL"):
        raise ErrorYaml(f"línea {n}: nulos no admitidos")
    if re.fullmatch(r"-?\d+", texto):
        return int(texto)
    if re.fullmatch(r"-?\d+\.\d+", texto):
        return float(texto)
    return texto


def leer_yaml(texto: str) -> list:
    """Documento = lista de mapas con sangría de 2 espacios. Devuelve estructuras de Python."""
    lineas = []
    for n, bruta in enumerate(texto.splitlines(), start=1):
        if "\t" in bruta:
            raise ErrorYaml(f"línea {n}: tabulador")
        if not bruta.strip() or bruta.lstrip().startswith("#"):
            continue
        sangria = len(bruta) - len(bruta.lstrip(" "))
        if sangria % 2:
            raise ErrorYaml(f"línea {n}: sangría impar")
        lineas.append((n, sangria, bruta.strip()))

    pos = 0

    def bloque(sangria: int):
        nonlocal pos
        if pos >= len(lineas):
            raise ErrorYaml("bloque vacío al final")
        _, s, contenido = lineas[pos]
        if s != sangria:
            raise ErrorYaml(f"línea {lineas[pos][0]}: sangría inesperada")
        return lista(sangria) if contenido.startswith("- ") or contenido == "-" else mapa(sangria)

    def valor_de(resto: str | None, sangria_hija: int, n: int):
        nonlocal pos
        if resto is None:
            if pos < len(lineas) and lineas[pos][1] >= sangria_hija:
                return bloque(lineas[pos][1])
            # Una lista puede ir al mismo nivel que su clave.
            if pos < len(lineas) and lineas[pos][1] == sangria_hija - 2 and lineas[pos][2].startswith("- "):
                return lista(sangria_hija - 2)
            raise ErrorYaml(f"línea {n}: clave sin valor")
        return escalar(resto, n)

    def mapa(sangria: int, primera: tuple[int, str] | None = None) -> dict:
        nonlocal pos
        resultado: dict = {}

        def entrada(n: int, contenido: str):
            m = PATRON_CLAVE.match(contenido)
            if not m:
                raise ErrorYaml(f"línea {n}: se esperaba clave: {contenido[:40]!r}")
            clave, resto = m.group(1), m.group(2)
            if clave in resultado:
                raise ErrorYaml(f"línea {n}: clave repetida {clave}")
            resultado[clave] = valor_de(resto, sangria + 2, n)

        if primera:
            entrada(*primera)
        while pos < len(lineas) and lineas[pos][1] == sangria and not lineas[pos][2].startswith("- "):
            n, _, contenido = lineas[pos]
            pos += 1
            entrada(n, contenido)
        if pos < len(lineas) and lineas[pos][1] > sangria:
            raise ErrorYaml(f"línea {lineas[pos][0]}: sangría inesperada")
        return resultado

    def lista(sangria: int) -> list:
        nonlocal pos
        resultado = []
        while pos < len(lineas) and lineas[pos][1] == sangria and lineas[pos][2].startswith("- "):
            n, _, contenido = lineas[pos]
            pos += 1
            resto = contenido[2:]
            if PATRON_CLAVE.match(resto):
                resultado.append(mapa(sangria + 2, (n, resto)))
            else:
                resultado.append(escalar(resto, n))
        if pos < len(lineas) and lineas[pos][1] > sangria:
            raise ErrorYaml(f"línea {lineas[pos][0]}: sangría inesperada")
        return resultado

    documento = bloque(0)
    if pos != len(lineas):
        raise ErrorYaml(f"línea {lineas[pos][0]}: contenido sobrante")
    if not isinstance(documento, list):
        raise ErrorYaml("el documento no es una lista")
    return documento


# --- Validación y conversión --------------------------------------------------------------------

def texto_en(entrada: dict, campo: str, maximo: int, codigo: str) -> str:
    valor = entrada.get(campo)
    if not isinstance(valor, dict) or not isinstance(valor.get("en"), str):
        raise ValueError(f"{codigo}: falta {campo}.en")
    texto = valor["en"].strip()
    if not texto or len(texto) > maximo or any(ord(c) < 32 for c in texto):
        raise ValueError(f"{codigo}: {campo}.en vacío, demasiado largo o con caracteres de control")
    return texto


def huella(titulo: str, descripcion: str) -> str:
    return hashlib.sha256(f"{titulo}\n{descripcion}".encode("utf-8")).hexdigest()[:16]


def convertir(entrada: dict) -> dict:
    codigo = entrada.get("code")
    if not isinstance(codigo, str) or not PATRON_CODIGO.match(codigo):
        raise ValueError(f"código no válido: {codigo!r}")
    categoria = entrada.get("category")
    if categoria not in CATEGORIAS:
        raise ValueError(f"{codigo}: categoría desconocida {categoria!r}")
    titulo = texto_en(entrada, "title", MAX_TITULO, codigo)
    descripcion = texto_en(entrada, "description", MAX_DESCRIPCION, codigo) if "description" in entrada else ""

    banderas = entrada.get("flags", {})
    if not isinstance(banderas, dict) or any(not isinstance(v, bool) for v in banderas.values()):
        raise ValueError(f"{codigo}: banderas no válidas")
    relacionados = entrada.get("related_codes", [])
    if not isinstance(relacionados, list) or any(not isinstance(r, str) or not PATRON_CODIGO.match(r) for r in relacionados):
        raise ValueError(f"{codigo}: códigos relacionados no válidos")
    revisado = entrada.get("reviewed")
    if revisado is not None and (not isinstance(revisado, str) or not PATRON_FECHA.match(revisado)):
        raise ValueError(f"{codigo}: fecha de revisión no válida")

    resultado = {
        "codigo": codigo,
        "categoria": categoria,
        "titulo_en": titulo,
        "huella": huella(titulo, descripcion),
    }
    # Orientativos: la app nunca los muestra como veredicto (ADR-0024).
    if banderas:
        resultado["banderas"] = {
            "testigo": banderas.get("mil"),
            "emisiones": banderas.get("emissions_relevant"),
            "ciclo_de_conduccion": banderas.get("drive_cycle_required"),
            "modo_emergencia": banderas.get("limp_mode_possible"),
        }
        resultado["banderas"] = {k: v for k, v in resultado["banderas"].items() if v is not None}
    if relacionados:
        resultado["relacionados"] = sorted(set(relacionados))
    if revisado:
        resultado["revisado_en_origen"] = revisado
    return resultado


def commit_del_clon(carpeta: Path) -> str:
    salida = subprocess.run(
        ["git", "-C", str(carpeta), "rev-parse", "HEAD"],
        capture_output=True, text=True, check=True, timeout=30,
    )
    return salida.stdout.strip()


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    clon = Path(sys.argv[1]).resolve()
    commit = commit_del_clon(clon)
    if commit != COMMIT_OBDEX:
        print(f"importar_obdex: el clon está en {commit} y se esperaba {COMMIT_OBDEX}")
        return 1
    licencia = (clon / "LICENSE-DATA").read_text(encoding="utf-8")
    if "CC0" not in licencia and "Creative Commons Zero" not in licencia and "CC0 1.0" not in licencia:
        print("importar_obdex: LICENSE-DATA ya no dice CC0: revisar ADR-0024 antes de importar")
        return 1

    codigos: dict[str, dict] = {}
    for archivo in sorted((clon / "data" / "generic").glob("*.yaml")):
        if archivo.stat().st_size > MAX_ARCHIVO:
            print(f"importar_obdex: {archivo.name} es demasiado grande")
            return 1
        try:
            entradas = leer_yaml(archivo.read_text(encoding="utf-8"))
        except ErrorYaml as error:
            print(f"importar_obdex: {archivo.name}: {error}")
            return 1
        for entrada in entradas:
            if not isinstance(entrada, dict):
                print(f"importar_obdex: {archivo.name}: entrada que no es un mapa")
                return 1
            try:
                convertido = convertir(entrada)
            except ValueError as error:
                print(f"importar_obdex: {archivo.name}: {error}")
                return 1
            if convertido["codigo"] in codigos:
                print(f"importar_obdex: código repetido {convertido['codigo']}")
                return 1
            codigos[convertido["codigo"]] = convertido

    cabecera = {
        "origen": {
            "proyecto": "OBDex",
            "repositorio": REPOSITORIO,
            "commit": COMMIT_OBDEX,
            "licencia": "CC0-1.0",
            "atribucion": "Datos de códigos OBD-II: obdex (CC0-1.0)",
        },
    }
    # Un código por línea: los cambios al subir de commit se leen bien en el diff.
    lineas = [json.dumps(codigos[c], ensure_ascii=False, separators=(",", ":")) for c in sorted(codigos)]
    texto = (
        "{\n"
        f'"origen":{json.dumps(cabecera["origen"], ensure_ascii=False, separators=(",", ":"))},\n'
        '"codigos":[\n' + ",\n".join(lineas) + "\n]\n}\n"
    )
    json.loads(texto)
    SALIDA.parent.mkdir(parents=True, exist_ok=True)
    SALIDA.write_text(texto, encoding="utf-8", newline="\n")
    print(f"importar_obdex: {len(codigos)} códigos de {COMMIT_OBDEX[:7]} en {SALIDA.relative_to(RAIZ).as_posix()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
