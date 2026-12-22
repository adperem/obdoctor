"""Genera el documento con el que una persona de taller revisa las fichas en español.

- Sale de `fichas-es.json`, así que siempre coincide con lo que muestra la app.
- Orden por riesgo de equivocarse: dudas concretas, códigos delicados con la ficha completa, los que
  dicen "puedes seguir", los de "con precaución" y el resto.
- Cada ficha aparece una sola vez. Las que solo cambian de cilindro van juntas.
- Escribe HTML para imprimir en `salida/`, que no se versiona. No se conecta a nada.

Solo biblioteca estándar. Uso: python -I scripts/documento_revision.py
"""

from __future__ import annotations

import json
import re
import sys
from html import escape
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
FICHAS = RAIZ / "Packages" / "Conocimiento" / "Sources" / "Conocimiento" / "Recursos" / "fichas-es.json"
SALIDA = RAIZ / "salida" / "revision-taller.html"

VEREDICTOS = {"para_ya": "Para ya", "solo_al_taller": "Solo hasta el taller",
              "con_precaucion": "Con precaución", "puedes_seguir": "Puedes seguir"}
GRAVEDADES = {"baja": "Baja", "media": "Media", "alta": "Alta", "critica": "Crítica"}

# Códigos en los que un mal consejo puede causar un accidente o romper el motor.
DELICADOS = (
    ("Parar de inmediato", "P0093 P0217 P0524"),
    ("Frenos, estabilidad y velocidad", "P0504 P0571 P0572 P0573 U0121 U0126 P0500 P0501 P0502 P0503"),
    ("Dirección, airbag, luces y cuadro", "U0131 U0151 U0140 U0155 U0001 U0073 U0100"),
    ("Aceleración y pérdida de fuerza de golpe", "P2119 P2100 P2101 P2135 P2138 P0638 P0507"),
    ("Presión de aceite y distribución", "P0520 P0521 P0522 P0523 P0012 P0016 P0219"),
    ("Refrigeración y aguja de temperatura", "P0480 P0481 P0691 P0692 P0115 P0116 P0117 P0118 P0119 P0126"),
    ("Combustible", "P0087 P0088 P0230 P0627 P0628"),
    ("Turbo y filtro de partículas", "P0234 P0244 P2262 P2458 P2459"),
    ("Batería y alternador", "P0562 P0563 P0620 P0621"),
    ("Cambio automático", "P0705 P0730 U0101"),
)

# (códigos a los que afecta, pregunta)
DUDAS = (
    ("P0504 P0571 P0572", "Decimos que, aunque falle el interruptor del pedal, los frenos siguen frenando. "
     "¿Es correcto en cualquier coche? ¿Basta con pedir que se comprueben las luces de freno?"),
    ("P0068 P0507 P2187 P2189 P2279", "Si el pedal del freno está duro, decimos que no se conduzca, por si la "
     "fuga de aire está en el servofreno. ¿Está bien planteado?"),
    ("P0562", "Decimos que, si se agota la batería, el coche se para y se puede perder la ayuda de la dirección. "
     "¿Es así? ¿Cuánto margen suele haber?"),
    ("P0520 P0521 P0522 P0523", "Suele ser el sensor de presión de aceite, pero ponemos gravedad alta y \"solo "
     "hasta el taller\". ¿Es exagerado, o debería ser incluso \"para ya\" hasta medir la presión?"),
    ("P2458 P2459", "Si el nivel de aceite pasa del máximo por el gasóleo de las regeneraciones, decimos que no "
     "se arranque. ¿Es correcto?"),
    ("P0170 P0172 P0173 P0175 P2188", "La mezcla rica, y la que no se sabe si va pobre o rica (P0170, P0173), dicen \"solo "
     "hasta el taller\" por el catalizador. La pobre (P0171, P0174, P2187, P2189) dice \"con precaución\". ¿Merece "
     "también ir solo al taller?"),
    ("P0325 P0327 P0328 P0330 P0332", "Con el sensor de picado averiado decimos \"con precaución\" y acelerar "
     "suave. ¿Hay riesgo real de dañar el motor?"),
    ("P0299 P2262 P2263", "Falta de presión del turbo: \"con precaución\", salvo que no haya ninguna presión "
     "(P2262), que es \"solo hasta el taller\". ¿Dónde pondrías el límite?"),
    ("P0420 P0421 P0430 P0431", "El catalizador gastado dice \"con precaución\". ¿Qué señales deberían mandar al "
     "coche directo al taller?"),
    ("P0125 P0128 P2181", "El termostato que se queda abierto dice \"puedes seguir\", vigilando el nivel de "
     "refrigerante. ¿Estás de acuerdo?"),
    ("P0442 P0455 P0456 P0457", "Las fugas de vapores de gasolina dicen \"puedes seguir\", también la grande "
     "(P0455). ¿Es prudente si no huele a gasolina?"),
    ("P0313", "Fallos de encendido con el depósito casi vacío: pedimos repostar, pero el veredicto es \"solo "
     "hasta el taller\". ¿Lo bajarías a \"con precaución\"?"),
    ("P0615 P0616", "Con el relé de arranque averiado decimos que se vaya al taller sin apagar el motor por el "
     "camino. ¿Es buen consejo?"),
)

PATRON_CODIGO = re.compile(r"\b[PCBU][0-3][0-9A-F]{3}\b")


def familia(ficha: dict) -> tuple:
    """Clave que comparten las fichas que solo cambian de cilindro."""
    def neutro(texto: str) -> str:
        texto = PATRON_CODIGO.sub("#", texto)
        texto = re.sub(r"\bcilindro \d", "cilindro #", texto)
        return re.sub(r"\b([Bb]obina de encendido|La) [A-H]\b", r"\1 #", texto)
    return (ficha["gravedad"], ficha["conduccion"], neutro(ficha["titulo"]), neutro(ficha["resumen"]),
            *map(neutro, ficha["que_revisar"]))


def lista(elementos: list[str]) -> str:
    return "<ul>" + "".join(f"<li>{escape(e)}</li>" for e in elementos) + "</ul>"


def etiqueta(ficha: dict) -> str:
    return (f'<span class="veredicto {ficha["conduccion"]}">{VEREDICTOS[ficha["conduccion"]]}</span> '
            f'<span class="gravedad">Gravedad {GRAVEDADES[ficha["gravedad"]].lower()}</span>')


def tarjeta(ficha: dict) -> str:
    return f"""<article>
<h3><b>{ficha["codigo"]}</b> {escape(ficha["titulo"])}</h3>
<p>{etiqueta(ficha)}</p>
<p>{escape(ficha["resumen"])}</p>
<div class="dos"><div><h4>Causas, de más a menos frecuente</h4>{lista(ficha["causas"])}</div>
<div><h4>Qué le decimos que mire o haga</h4>{lista(ficha["que_revisar"])}</div></div>
<p class="respuesta"><span class="caja"></span> Bien <span class="caja"></span> Cambiar veredicto a:
<i></i> <span class="caja"></span> Corregir texto: <i class="largo"></i></p>
</article>"""


def tabla(fichas: list[dict]) -> str:
    grupos: dict[tuple, list[dict]] = {}
    for ficha in fichas:
        grupos.setdefault(familia(ficha), []).append(ficha)
    filas = []
    for grupo in grupos.values():
        primera = grupo[0]
        codigos = "<br>".join(f"<b>{f['codigo']}</b>" for f in grupo)
        nota = f'<p class="nota">Mismo texto en los {len(grupo)}, cada uno con su cilindro.</p>' if len(grupo) > 1 else ""
        filas.append(f"""<tr><td class="codigo">{codigos}</td>
<td><b>{escape(primera["titulo"])}</b><br>{escape(primera["resumen"])}{nota}</td>
<td>{lista(primera["que_revisar"])}</td>
<td class="opinion"><span class="caja"></span> Bien<br><span class="caja"></span> Cambiar:</td></tr>""")
    return ("<table><thead><tr><th>Código</th><th>Qué le decimos</th><th>Qué le decimos que mire o haga</th>"
            "<th>Tu opinión</th></tr></thead><tbody>" + "".join(filas) + "</tbody></table>")


ESTILO = """
@page { size: A4; margin: 14mm 13mm 16mm; @bottom-center { content: "Página " counter(page) " de " counter(pages); font: 8pt 'Segoe UI', sans-serif; color: #555; } }
* { box-sizing: border-box; }
body { font: 9.5pt/1.38 'Segoe UI', system-ui, sans-serif; color: #1a1a1a; margin: 0 auto; max-width: 190mm; }
h1 { font-size: 20pt; line-height: 1.15; margin: 0 0 3mm; }
h2 { font-size: 14pt; margin: 9mm 0 2mm; padding-top: 2mm; border-top: 1.5pt solid #1a1a1a; break-after: avoid; }
h2.pagina { break-before: page; margin-top: 0; }
.tema { font-size: 11pt; margin: 6mm 0 2mm; break-after: avoid; }
h3 { font-size: 11pt; margin: 0 0 1mm; font-weight: 600; }
h4 { font-size: 8.5pt; margin: 1mm 0 .5mm; color: #444; }
p { margin: 0 0 1.5mm; }
ul { margin: 0; padding-left: 4mm; }
article { border: .6pt solid #999; padding: 3mm; margin: 0 0 3mm; break-inside: avoid; }
.dos { display: grid; grid-template-columns: 1fr 1fr; gap: 5mm; font-size: 9pt; }
.veredicto { font-weight: 700; border: 1pt solid #1a1a1a; padding: 0 1.5mm; }
.para_ya { background: #1a1a1a; color: #fff; }
.solo_al_taller { background: #d9d9d9; }
.gravedad { color: #444; margin-left: 2mm; }
.respuesta { margin: 2.5mm 0 0; }
.caja { display: inline-block; width: 3.2mm; height: 3.2mm; border: .8pt solid #1a1a1a; vertical-align: -.4mm; margin-left: 1.5mm; }
.respuesta .caja:first-child, .opinion .caja { margin-left: 0; }
i { display: inline-block; width: 30mm; border-bottom: .6pt solid #1a1a1a; }
i.largo { width: 52mm; }
.linea { border-bottom: .6pt solid #777; height: 7mm; }
.duda { break-inside: avoid; margin-bottom: 4mm; }
.nota { color: #444; font-size: 8.5pt; margin: 1mm 0 0; }
table { border-collapse: collapse; width: 100%; font-size: 8.5pt; line-height: 1.32; }
thead { display: table-header-group; }
th, td { border: .5pt solid #999; padding: 1.4mm 1.6mm; vertical-align: top; text-align: left; }
th { background: #eee; }
tr { break-inside: avoid; }
.codigo { width: 14mm; }
.opinion { width: 32mm; }
"""

INTRO = """<h1>Revisión de los consejos de la app</h1>
<p>Gracias por ayudarnos. Esta app lee los códigos de avería de un coche y le explica al conductor, sin tecnicismos,
qué pasa y si puede seguir conduciendo. <b>Los textos no los ha revisado todavía nadie de taller.</b> Las causas salen
de una base de datos pública; los veredictos y casi todos los consejos los hemos redactado nosotros con ayuda de una IA.</p>
<p><b>Lo que más nos importa:</b> que ningún consejo ponga a alguien en peligro o le haga romper el motor. Después, que
no asustemos ni mandemos al taller sin motivo.</p>
<p><b>Cómo hacerlo:</b> va de más a menos importante. Si solo tienes un rato, haz las dudas y la parte 1. Marca "Bien" o
escribe el cambio. Si algo depende de la marca o del motor, anótalo.</p>
<table><thead><tr><th>Veredicto</th><th>Lo que lee el conductor</th></tr></thead><tbody>
<tr><td>Para ya</td><td>Para en cuanto puedas hacerlo con seguridad y pide asistencia.</td></tr>
<tr><td>Solo hasta el taller</td><td>Conduce solo lo justo para llegar al taller.</td></tr>
<tr><td>Con precaución</td><td>Puedes conducir con cuidado. Llévalo al taller pronto.</td></tr>
<tr><td>Puedes seguir</td><td>Puedes seguir conduciendo. Llévalo al taller cuando te venga bien.</td></tr></tbody></table>
<p style="margin-top:4mm">Nombre: <i class="largo"></i> &nbsp; Años de taller: <i></i> &nbsp; Fecha: <i></i></p>"""


def generar(fichas: list[dict]) -> str:
    por_codigo = {f["codigo"]: f for f in fichas}
    delicados = [c for _, codigos in DELICADOS for c in codigos.split()]
    citados = delicados + [c for codigos, _ in DUDAS for c in codigos.split()]
    faltan = sorted({c for c in citados if c not in por_codigo})
    if faltan or len(set(delicados)) != len(delicados):
        raise ValueError(f"códigos sin ficha: {faltan}; o delicados repetidos")

    dudas = "".join(f'<div class="duda"><p><b>{n}.</b> {escape(pregunta)} <span class="nota">({", ".join(codigos.split())})'
                    '</span></p><div class="linea"></div><div class="linea"></div></div>'
                    for n, (codigos, pregunta) in enumerate(DUDAS, 1))
    tarjetas = "".join(f'<h3 class="tema">{escape(tema)}</h3>' + "".join(tarjeta(por_codigo[c]) for c in codigos.split())
                       for tema, codigos in DELICADOS)
    resto = [f for f in fichas if f["codigo"] not in set(delicados)]
    partes = []
    for numero, (clave, explicacion) in enumerate((
            ("puedes_seguir", "Aquí el riesgo es quedarnos cortos: ¿hay alguno con el que no dejarías seguir?"),
            ("con_precaucion", "¿Alguno debería ir directo al taller, o es menos grave de lo que decimos?"),
            ("solo_al_taller", "¿Alguno debería parar de inmediato, o estamos exagerando?")), 2):
        grupo = [f for f in resto if f["conduccion"] == clave]
        partes.append(f'<h2 class="pagina">Parte {numero}. {VEREDICTOS[clave]} ({len(grupo)} códigos)</h2>'
                      f"<p>{explicacion}</p>{tabla(grupo)}")
    if len(delicados) + sum(f["conduccion"] != "para_ya" for f in resto) != len(fichas):
        raise ValueError("alguna ficha se queda fuera del documento")
    return (f'<!DOCTYPE html><html lang="es"><head><meta charset="utf-8"><title>Revisión de los consejos de la app</title>'
            f"<style>{ESTILO}</style></head><body>{INTRO}"
            f'<h2 class="pagina">Dudas concretas</h2>{dudas}'
            f'<h2 class="pagina">Parte 1. Los más delicados ({len(delicados)} códigos)</h2>{tarjetas}{"".join(partes)}'
            "</body></html>\n")


def main() -> int:
    fichas = json.loads(FICHAS.read_text(encoding="utf-8"))["fichas"]
    SALIDA.parent.mkdir(exist_ok=True)
    SALIDA.write_text(generar(fichas), encoding="utf-8", newline="\n")
    print(f"documento_revision: {len(fichas)} fichas en {SALIDA.relative_to(RAIZ).as_posix()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
