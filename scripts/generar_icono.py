"""Dibuja el icono de la app: un conector OBD-II con una marca de comprobado.

Solo biblioteca estándar. El resultado se versiona; se vuelve a ejecutar si cambia el dibujo.

    python -I scripts/generar_icono.py
"""

import struct
import zlib
from pathlib import Path

LADO = 1024
MUESTRAS = 3  # por eje, para suavizar los bordes

FONDO_ARRIBA = (22, 58, 94)
FONDO_ABAJO = (9, 27, 46)
CUERPO = (240, 244, 248)
PIN = (22, 58, 94)
DISCO = (46, 190, 120)
MARCA = (255, 255, 255)

# El conector: más ancho arriba que abajo, con las esquinas redondeadas.
CONECTOR = [(172, 300), (852, 300), (760, 660), (264, 660)]
RADIO_CONECTOR = 46

# Dos filas de ocho pines.
PINES = [
    (x, y, 40, 86)
    for y, x0, paso in ((366, 236, 73), (508, 268, 64))
    for x in (x0 + paso * i for i in range(8))
]

CENTRO_DISCO = (738, 690)
RADIO_DISCO = 168
TRAZO = [(662, 694), (718, 750), (820, 632)]
ANCHO_TRAZO = 50

DESTINO = Path(__file__).resolve().parent.parent / "Obdoctor" / "Assets.xcassets" / "AppIcon.appiconset" / "icono-1024.png"


def distancia_a_segmento(x, y, a, b):
    (ax, ay), (bx, by) = a, b
    dx, dy = bx - ax, by - ay
    t = max(0.0, min(1.0, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)))
    return ((x - ax - t * dx) ** 2 + (y - ay - t * dy) ** 2) ** 0.5


def dentro_de_poligono(x, y, puntos):
    dentro = False
    for (ax, ay), (bx, by) in zip(puntos, puntos[1:] + puntos[:1]):
        if (ay > y) != (by > y) and x < ax + (y - ay) * (bx - ax) / (by - ay):
            dentro = not dentro
    return dentro


def en_conector(x, y):
    if dentro_de_poligono(x, y, CONECTOR):
        return True
    lados = zip(CONECTOR, CONECTOR[1:] + CONECTOR[:1])
    return any(distancia_a_segmento(x, y, a, b) <= RADIO_CONECTOR for a, b in lados)


def en_pin(x, y):
    for px, py, ancho, alto in PINES:
        radio = ancho / 2
        cx = px + radio
        cy = max(py + radio, min(py + alto - radio, y))
        if (x - cx) ** 2 + (y - cy) ** 2 <= radio * radio:
            return True
    return False


def color(x, y):
    dx, dy = x - CENTRO_DISCO[0], y - CENTRO_DISCO[1]
    distancia = (dx * dx + dy * dy) ** 0.5
    if distancia <= RADIO_DISCO:
        if any(distancia_a_segmento(x, y, a, b) <= ANCHO_TRAZO / 2 for a, b in zip(TRAZO, TRAZO[1:])):
            return MARCA
        return DISCO
    t = y / LADO
    fondo = tuple(a + (b - a) * t for a, b in zip(FONDO_ARRIBA, FONDO_ABAJO))
    # Un margen del color del fondo separa el disco del conector.
    if distancia <= RADIO_DISCO + 30:
        return fondo
    if en_conector(x, y):
        return PIN if en_pin(x, y) else CUERPO
    return fondo


def pixel(px, py):
    suma = [0.0, 0.0, 0.0]
    for i in range(MUESTRAS):
        for j in range(MUESTRAS):
            muestra = color(px + (i + 0.5) / MUESTRAS, py + (j + 0.5) / MUESTRAS)
            for k in range(3):
                suma[k] += muestra[k]
    total = MUESTRAS * MUESTRAS
    return bytes(round(v / total) for v in suma)


def plano(px, py):
    """Verdadero si todo el píxel y sus alrededores son del mismo color: se calcula con una muestra."""
    base = color(px + 0.5, py + 0.5)
    return all(color(px + dx, py + dy) == base for dx, dy in ((0, 0), (1, 0), (0, 1), (1, 1)))


def trozo(tipo, datos):
    cuerpo = tipo + datos
    return struct.pack(">I", len(datos)) + cuerpo + struct.pack(">I", zlib.crc32(cuerpo))


def main():
    filas = bytearray()
    for py in range(LADO):
        filas.append(0)  # sin filtro
        for px in range(LADO):
            if plano(px, py):
                filas += bytes(round(v) for v in color(px + 0.5, py + 0.5))
            else:
                filas += pixel(px, py)
    # RGB sin canal alfa: la App Store no admite iconos con transparencia.
    cabecera = struct.pack(">IIBBBBB", LADO, LADO, 8, 2, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + trozo(b"IHDR", cabecera) + trozo(b"IDAT", zlib.compress(bytes(filas), 9)) + trozo(b"IEND", b"")
    DESTINO.parent.mkdir(parents=True, exist_ok=True)
    DESTINO.write_bytes(png)
    print(f"Icono escrito en {DESTINO} ({len(png)} bytes)")


if __name__ == "__main__":
    main()
