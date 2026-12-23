"""Genera los títulos en español de los códigos sin ficha a partir de los de OBDex (ADR-0024).

Los títulos de OBDex combinan unas pocas piezas: "Fuel Pump B Control Circuit Low (Bank 1)". En lugar de
traducir miles de frases, `scripts/glosario-titulos.txt` traduce cada pieza y cada problema una sola vez, y
este script monta "Control de la bomba de combustible B: señal baja en el circuito (bancada 1)".

- Son traducciones automáticas sin revisar: la app lo dice y nunca les pone gravedad ni consejo.
- Corregir un término en el glosario corrige todos sus códigos. El JSON no se edita a mano.
- Si un título no se puede traducir entero, el script falla y lo enseña: no deja textos a medias.

Solo biblioteca estándar. Uso:
    python -I scripts/generar_titulos.py              escribe titulos-es.json
    python -I scripts/generar_titulos.py --comprobar  falla si el JSON no es el que saldría ahora
"""

from __future__ import annotations

import json
import re
import sys
from functools import lru_cache
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
RECURSOS = RAIZ / "Packages" / "Conocimiento" / "Sources" / "Conocimiento" / "Recursos"
GLOSARIO = RAIZ / "scripts" / "glosario-titulos.txt"
SALIDA = RECURSOS / "titulos-es.json"

MAX_TITULO = 200
PATRON_PROHIBIDO = re.compile(r"->|<-|=>|[←-⇿⟰-⟿⤀-⥿]|https?://|[\x00-\x1F~@{}]")
SECCIONES = ("lugares", "problemas", "avisos", "sufijos", "piezas", "frases")
ARTICULOS = {"el", "la", "los", "las"}

HUECO = re.compile(r'"([A-Z])"|(?<![\w/.+&-])([A-Z]|\d+)(?![\w/+&-]|\.\d)')
BANCADA = re.compile(
    r"\s*[-,]?\s*\(?\b(?:Banks? ?(?P<b>\d(?:/(?:Bank ?)?\d)?)(?:,? (?P<que>Sensor|Unit)s? (?P<s>[A-Z\d](?:/\d)?))?"
    r"|Sensor (?P<s2>\d),? Bank (?P<b2>\d))\)?(?=$|[\s,])"
)
# "Bank 1 Sensor 1/Bank 2 Sensor 1": dos sondas que se comparan o se confunden.
DOS_SENSORES = re.compile(r"\s*\(?Bank (\d) Sensor (\d) ?/ ?Bank (\d) Sensor (\d)\)?")
# "Circuit A High" es "el circuito A": la letra va con la pieza.
CIRCUITO_LETRA = re.compile(r" Circuit ([A-Z]|\d{1,2})(?=$| |/Open)")
PAREJA = re.compile(r"(.+?)(?: Circuit)? ([A-Z]|\d)/([A-Z]|\d)(?: Voltage)? Correlation")
# Solo delante de la pieza: detrás, "Driver" es una etapa de control y no el conductor.
SOLO_DELANTE = {"Driver", "Passenger", "Cold Start", "Front/Passenger"}


class SinTraducir(Exception):
    pass


def leer_glosario(texto: str) -> dict[str, dict[str, str]]:
    secciones: dict[str, dict[str, str]] = {s: {} for s in SECCIONES}
    actual = None
    for n, linea in enumerate(texto.splitlines(), 1):
        linea = linea.strip()
        if not linea or linea.startswith("#"):
            continue
        if linea.startswith("["):
            actual = secciones.get(linea[1:-1])
            if actual is None:
                raise ValueError(f"glosario, línea {n}: sección desconocida {linea}")
            continue
        ingles, separador, espanol = linea.partition(" = ")
        if actual is None or not separador or not ingles.strip() or not espanol.strip():
            raise ValueError(f"glosario, línea {n}: se esperaba 'inglés = español'")
        if ingles.strip() in actual:
            raise ValueError(f"glosario, línea {n}: repetido {ingles.strip()!r}")
        actual[ingles.strip()] = espanol.strip()
    return secciones


def rellenar(plantilla: str, valores: list[str]) -> str:
    """Pone las letras y números en los huecos: @ en orden, o {1}, {2} si cambian de sitio."""
    if "{1}" in plantilla:
        return re.sub(r"\{(\d)\}", lambda m: valores[int(m[1]) - 1], plantilla)
    resto = list(valores)
    texto = re.sub("@", lambda _: resto.pop(0) if resto else "@", plantilla)
    if resto or "@" in texto:
        raise SinTraducir(f"huecos que no cuadran en {plantilla!r}")
    return texto


class Traductor:
    def __init__(self, glosario: dict[str, dict[str, str]]):
        self.g = glosario
        # Lo más largo primero: "Circuit Range/Performance" antes que "Performance".
        self.problemas = [
            (clave.rpartition("@")[2],
             re.compile(rf"(.+?)\s*[-:]?\s+{re.escape(clave).replace('@', '([A-Z]|[0-9]+)')}"),
             glosario["problemas"][clave])
            for clave in sorted(glosario["problemas"], key=len, reverse=True)
        ]
        self.sufijos = [
            (s, re.compile(rf"(.+?)\s*[-/]?\s+{re.escape(s)}(?: ([A-Z]|\d+))?"), glosario["sufijos"][s])
            for s in sorted(glosario["sufijos"], key=len, reverse=True)
        ]
        self.lugares = sorted(glosario["lugares"], key=len, reverse=True)
        self.nombre = lru_cache(maxsize=None)(self._nombre)

    def buscar(self, seccion: str, ingles: str) -> str | None:
        tabla = self.g[seccion]
        if ingles in tabla and "@" not in tabla[ingles]:
            return tabla[ingles]
        valores: list[str] = []

        def hueco(m: re.Match) -> str:
            valores.append(m[1] or m[2])
            return "@"

        clave = HUECO.sub(hueco, ingles)
        return rellenar(tabla[clave], valores) if clave in tabla else None

    def _nombre(self, ingles: str) -> tuple[str, tuple[str, ...]] | None:
        """Traduce una pieza. Devuelve el texto con su artículo (o ~ si no lleva) y los lugares."""
        directo = self.buscar("piezas", ingles)
        if directo:
            return directo, ()
        for lugar in self.lugares:
            detras = ingles if lugar in SOLO_DELANTE else ingles.removesuffix(" " + lugar)
            for resto in (ingles.removeprefix(lugar + " "), detras):
                if resto != ingles and (dentro := self.nombre(resto.strip(" -"))):
                    return dentro[0], (self.g["lugares"][lugar], *dentro[1])
        for sufijo, patron, plantilla in self.sufijos:
            # La búsqueda de texto descarta casi todo sin gastar una expresión regular.
            m = patron.fullmatch(ingles) if sufijo in ingles else None
            if m and (dentro := self.nombre(m[1])):
                letra = f" {m[2]}" if m[2] else ""
                texto, lugares = dentro
                if texto.startswith("~"):
                    return f"{plantilla} de {texto[1:]}{letra}", lugares
                return f"{plantilla}{letra} {de(texto)}", lugares
        m = re.fullmatch(r"(.+) ([A-Z]|\d+|[A-Z][/-][A-Z](?:-[A-Z])?|\d/\d)", ingles)
        if m and (dentro := self.nombre(m[1])):
            return f"{dentro[0]} {m[2]}", dentro[1]
        return None

    def titulo(self, ingles: str) -> str:
        lugares: list[str] = []

        def bancada(m: re.Match) -> str:
            b, s = m["b"] or m["b2"], m["s"] or m["s2"]
            que = "unidad" if m["que"] == "Unit" else "sensor"
            donde = f"bancada {b}" if len(b) == 1 else f"bancadas {b[0]} y {b[-1]}"
            lugares.append(donde + (f", {que} {s}" if s else ""))
            return ""

        limpio = ingles.replace("—", "-").replace("–", "-")
        limpio = re.sub(r" - Duplicate Listing of \w+", "", limpio)
        if m := DOS_SENSORES.search(limpio):
            lugares.append(f"bancada {m[1]}, sensor {m[2]}, y bancada {m[3]}, sensor {m[4]}")
            limpio = limpio.replace(m[0], "")
        limpio = re.sub(r"\s+", " ", BANCADA.sub(bancada, limpio)).strip(" -,")
        limpio = CIRCUITO_LETRA.sub(r" \1 Circuit", limpio)
        candidatos = [(limpio, lugares)]
        for patron, lugar in ((r"Cold Start ", "arranque en frío"), (r"Cylinder (\d+) (?:- )?(?!Head)", "cilindro {}")):
            texto, sitio = candidatos[-1]
            if m := re.match(patron, texto):
                candidatos.append((texto[m.end():], [lugar.format(*m.groups()), *sitio]))
        for texto, sitio in candidatos:
            resultado = self._partir(texto)
            if resultado:
                cuerpo, mas = resultado
                sitios = list(dict.fromkeys([*mas, *sitio]))
                return cuerpo + (f" ({', '.join(sitios)})" if sitios else "")
        raise SinTraducir(limpio)

    def _partir(self, texto: str) -> tuple[str, list[str]] | None:
        frase = self.buscar("frases", texto)
        if frase:
            return mayuscula(frase), []
        for aviso, problema in self.g["avisos"].items():
            if texto.startswith(aviso + " "):
                resto = texto.removeprefix(aviso + " ")
                if n := self.nombre(resto) or self.nombre(resto.removesuffix(" Circuit")):
                    return f"{mayuscula(sin_articulo(n[0]))}: {problema}", list(n[1])
        if (m := PAREJA.fullmatch(texto)) and (n := self.nombre(m[1])):
            return f"{mayuscula(sin_articulo(n[0]))}: las señales {m[2]} y {m[3]} no cuadran entre sí", list(n[1])
        if texto.endswith(" Correlation"):
            pareja = texto.removesuffix(" Correlation")
            # "Starter/Generator Position Sensor" es una sola pieza, no dos.
            if n := self.nombre(pareja):
                return f"{mayuscula(sin_articulo(n[0]))}: las señales no cuadran entre sí", list(n[1])
            for m in re.finditer(r" - | / |/", pareja):
                a, b = self.nombre(pareja[:m.start()]), self.nombre(pareja[m.end():])
                if a and b:
                    return f"{mayuscula(sin_articulo(a[0]))} y {sin_articulo(b[0])}: no cuadran entre sí", [*a[1], *b[1]]
        for final, patron, plantilla in self.problemas:
            m = patron.fullmatch(texto) if texto.endswith(final) else None
            if m and (n := self.nombre(m[1].strip(" -"))):
                problema = rellenar(plantilla, list(m.groups()[1:]))
                return f"{mayuscula(sin_articulo(n[0]))}: {problema}", list(n[1])
        if n := self.nombre(texto):
            return f"{mayuscula(sin_articulo(n[0]))}: fallo", list(n[1])
        return None


def de(texto: str) -> str:
    return "del " + texto[3:] if texto.startswith("el ") else "de " + texto


def sin_articulo(texto: str) -> str:
    if texto.startswith("~"):
        return texto[1:]
    articulo, _, resto = texto.partition(" ")
    return resto if articulo in ARTICULOS else texto


def mayuscula(texto: str) -> str:
    return texto[0].upper() + texto[1:]


def generar() -> tuple[str, list[tuple[str, str]]]:
    obdex = json.loads((RECURSOS / "obdex.json").read_text(encoding="utf-8"))
    con_ficha = {f["codigo"] for f in json.loads((RECURSOS / "fichas-es.json").read_text(encoding="utf-8"))["fichas"]}
    traductor = Traductor(leer_glosario(GLOSARIO.read_text(encoding="utf-8")))
    titulos: dict[str, str] = {}
    faltan: list[tuple[str, str]] = []
    for codigo in obdex["codigos"]:
        if codigo["codigo"] in con_ficha:
            continue
        try:
            titulos[codigo["codigo"]] = traductor.titulo(codigo["titulo_en"])
        except SinTraducir as error:
            faltan.append((codigo["codigo"], str(error)))
    lineas = [f"{json.dumps(c)}:{json.dumps(titulos[c], ensure_ascii=False)}" for c in sorted(titulos)]
    texto = ('{\n"version":1,\n' + f'"commit":{json.dumps(obdex["origen"]["commit"])},\n'
             + '"titulos":{\n' + ",\n".join(lineas) + "\n}\n}\n")
    return texto, faltan


def main() -> int:
    texto, faltan = generar()
    if faltan:
        print(f"generar_titulos: {len(faltan)} títulos sin traducir; amplía {GLOSARIO.name}")
        for codigo, ingles in faltan[:40]:
            print(f"  {codigo} {ingles}")
        return 1
    largos = [c for c, t in json.loads(texto)["titulos"].items() if len(t) > MAX_TITULO]
    if largos:
        print(f"generar_titulos: pasan de {MAX_TITULO} caracteres: {', '.join(largos)}")
        return 1
    raros = [c for c, t in json.loads(texto)["titulos"].items() if PATRON_PROHIBIDO.search(t)]
    if raros:
        print(f"generar_titulos: con flechas, URL, huecos o caracteres de control: {', '.join(raros)}")
        return 1
    if "--comprobar" in sys.argv[1:]:
        if not SALIDA.exists() or SALIDA.read_text(encoding="utf-8") != texto:
            print("generar_titulos: titulos-es.json no está al día; ejecuta python -I scripts/generar_titulos.py")
            return 1
        print(f"generar_titulos: correcto ({len(json.loads(texto)['titulos'])} títulos)")
        return 0
    SALIDA.write_text(texto, encoding="utf-8", newline="\n")
    print(f"generar_titulos: {len(json.loads(texto)['titulos'])} títulos en {SALIDA.relative_to(RAIZ).as_posix()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
