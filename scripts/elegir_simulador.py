"""Imprime el destino de xcodebuild para el iPhone de simulador más reciente disponible.

Así CI no depende del nombre de un modelo concreto, que cambia con cada Xcode.
Uso: python3 -I scripts/elegir_simulador.py   (solo en macOS con Xcode)
"""

from __future__ import annotations

import json
import re
import subprocess
import sys


def version(runtime: str) -> tuple[int, ...]:
    # com.apple.CoreSimulator.SimRuntime.iOS-26-2
    m = re.search(r"iOS-(\d+)(?:-(\d+))?(?:-(\d+))?$", runtime)
    return tuple(int(x) for x in m.groups() if x) if m else ()


def main() -> int:
    salida = subprocess.run(
        ["xcrun", "simctl", "list", "devices", "available", "--json"],
        check=True, capture_output=True, text=True,
    ).stdout
    dispositivos = json.loads(salida)["devices"]
    candidatos = []
    for runtime, lista in dispositivos.items():
        v = version(runtime)
        if not v:
            continue
        for d in lista:
            if d.get("isAvailable") and d["name"].startswith("iPhone"):
                candidatos.append((v, d["name"], d["udid"]))
    if not candidatos:
        print("No hay simuladores de iPhone disponibles", file=sys.stderr)
        return 1
    v, nombre, udid = max(candidatos)
    print(f"id={udid}")
    print(f"Elegido {nombre} con iOS {'.'.join(map(str, v))}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
