"""Tests de capturar_coche.py contra un ELM327 falso por TCP. Todos los VIN son inventados.

Uso: python -I scripts/probar_capturar_coche.py   (solo biblioteca estándar)
"""

from __future__ import annotations

import importlib.util
import json
import socket
import tempfile
import threading
import unittest
from pathlib import Path

# Con -I la carpeta del script no está en sys.path: se carga por su ruta.
_ruta = Path(__file__).resolve().parent / "capturar_coche.py"
_especificacion = importlib.util.spec_from_file_location("capturar_coche", _ruta)
cc = importlib.util.module_from_spec(_especificacion)
_especificacion.loader.exec_module(cc)

VIN = "WVWAAA1KZ9W123456"
SECRETO = VIN[3:]


def linea(cabecera: str, datos: list[int], espacios: bool = False) -> str:
    return (" " if espacios else "").join([cabecera, *(f"{b:02X}" for b in datos)])


def vin_can(cabecera: str = "7E8", vin: str = VIN, espacios: bool = False) -> list[str]:
    mensaje = [0x49, 0x02, 0x01, *vin.encode()]
    return [
        linea(cabecera, [0x10, 0x14, *mensaje[:6]], espacios),
        linea(cabecera, [0x21, *mensaje[6:13]], espacios),
        linea(cabecera, [0x22, *mensaje[13:]], espacios),
    ]


def vin_clasico(comprobacion=cc.suma) -> list[str]:
    relleno = [0, 0, 0, *VIN.encode()]
    resultado = []
    for n in range(5):
        octetos = [0x48, 0x6B, 0x10, 0x49, 0x02, n + 1, *relleno[n * 4:n * 4 + 4]]
        resultado.append("".join(f"{b:02X}" for b in [*octetos, comprobacion(octetos)]))
    return resultado


def leer_vin(respuesta: str, protocolo: str = "6") -> str:
    """Decodifica por separado, sin usar la función que sustituye."""
    datos = b""
    for texto in sorted(t.replace(" ", "") for t in respuesta.replace(">", "").split("\r") if t.strip()):
        if protocolo == "6":
            octetos = bytes.fromhex(texto[3:])
            datos += octetos[5:] if octetos[0] == 0x10 else octetos[1:]
        else:
            datos += bytes.fromhex(texto)[6:-1]
    return datos.replace(b"\0", b"").decode()


class ElmFalso:
    """Adaptador por TCP que contesta con una tabla y apunta lo que recibe."""

    def __init__(self, cambios: dict[str, str | None] | None = None, vin: list[str] | None = None, dpn: str = "A6"):
        self.recibidos: list[str] = []
        self.tabla: dict[str, str | None] = {
            "ATZ": "ATZ\r\r\rELM327 v1.5", "ATE0": "ATE0\rOK", "ATL0": "OK", "ATS0": "OK", "ATH1": "OK",
            "ATSP0": "OK", "ATI": "ELM327 v1.5", "ATRV": "12.4V", "ATDPN": dpn,
            # PID 01, 0C, 0D y 20; en el segundo bloque, 21.
            "0100": "SEARCHING...\r7E806410080180001",
            "0120": "7E806412080000000",
            "0101": "7E806410181076500", "010C": "7E804410C0000", "010D": "7E803410D00", "0121": "7E8044121002A",
            "03": "7E80443010420", "07": "7E8024700", "0A": "7E8037F0A11",
            "0900": "7E806490040000000", "0902": "\r".join(vin if vin is not None else vin_can()),
            **(cambios or {}),
        }
        cliente, self._servidor = socket.socketpair()
        self.cliente = cliente
        self._hilo = threading.Thread(target=self._atender, daemon=True)
        self._hilo.start()

    def _atender(self) -> None:
        with self._servidor:
            self._contestar()

    def _contestar(self) -> None:
        pendiente = b""
        while True:
            try:
                trozo = self._servidor.recv(1024)
            except OSError:
                return
            if not trozo:
                return
            pendiente += trozo
            while b"\r" in pendiente:
                comando, pendiente = pendiente.split(b"\r", 1)
                texto = comando.decode()
                self.recibidos.append(texto)
                respuesta = self.tabla.get(texto, "NO DATA")
                if respuesta is None:  # se corta la conexión
                    return
                # En dos trozos, como llega de verdad.
                salida = (respuesta + "\r\r>").encode("latin-1")
                self._servidor.sendall(salida[:7])
                self._servidor.sendall(salida[7:])

    def capturar(self) -> dict:
        with self.cliente:
            intercambios, protocolo, motivo = cc.capturar(cc.Adaptador(self.cliente))
        self._hilo.join(timeout=2)
        return {
            "version": 1, "fecha": "2026-12-22", "coche": "Coche de prueba 2012", "adaptador": "Clon",
            "protocolo": protocolo, "vin": "real", "parada": motivo, "intercambios": intercambios,
        }


def respuesta_vin(captura: dict) -> str:
    return next(i["respuesta"] for i in captura["intercambios"] if i["comando"] == "0902")


class ListaBlanca(unittest.TestCase):
    def test_solo_servicios_de_lectura(self):
        admitidos = {s for s in range(256) for resto in ("", "00", "0000") if cc.permitido(f"{s:02X}{resto}")}
        self.assertEqual(admitidos, {0x01, 0x02, 0x03, 0x07, 0x09, 0x0A})

    def test_rechaza_lo_que_no_es_lectura(self):
        for comando in ("04", "", "14FF00", "2EF190", "ATMA", "ATPP0CSV23", "ATSH7E0", "0C", "010C0D", "03\r04", "atz"):
            self.assertFalse(cc.permitido(comando), comando)

    def test_un_comando_prohibido_no_llega_al_adaptador(self):
        elm = ElmFalso()
        with elm.cliente, self.assertRaises(cc.ErrorCaptura):
            cc.Adaptador(elm.cliente).enviar("04", 1)
        elm._hilo.join(timeout=2)
        self.assertEqual(elm.recibidos, [])

    def test_solo_ip_privadas(self):
        self.assertEqual(cc.direccion_privada("192.168.0.10"), "192.168.0.10")
        for ip in ("8.8.8.8", "127.0.0.1", "172.32.0.1", "adaptador.local", "::1", ""):
            with self.assertRaises(cc.ErrorCaptura):
                cc.direccion_privada(ip)


class Captura(unittest.TestCase):
    def test_captura_completa(self):
        elm = ElmFalso()
        captura = elm.capturar()
        self.assertIsNone(captura["parada"])
        self.assertEqual(captura["protocolo"], "6")
        self.assertEqual(elm.recibidos[:6], ["ATZ", "ATE0", "ATL0", "ATS0", "ATH1", "ATSP0"])
        for comando in ("0101", "010C", "010D", "0120", "0121", "03", "07", "0A", "020200", "0902"):
            self.assertIn(comando, elm.recibidos)
        self.assertNotIn("0140", elm.recibidos)
        self.assertTrue(all(cc.permitido(c) for c in elm.recibidos))
        self.assertTrue(all(i["completa"] and i["respuesta"].endswith(">") for i in captura["intercambios"]))

    def test_sin_contacto(self):
        captura = ElmFalso({"0100": "SEARCHING...\rUNABLE TO CONNECT"}).capturar()
        self.assertIn("contacto", captura["parada"])
        self.assertEqual(captura["intercambios"][-1]["comando"], "0100")

    def test_clon_sin_cabeceras(self):
        captura = ElmFalso({"ATH1": "?"}).capturar()
        self.assertIn("ATH1", captura["parada"])

    def test_comando_opcional_no_admitido(self):
        self.assertIsNone(ElmFalso({"ATL0": "?", "ATS0": "?"}).capturar()["parada"])

    def test_protocolo_de_camion(self):
        self.assertIn("protocolo", ElmFalso(dpn="AA").capturar()["parada"])

    def test_desconexion_a_mitad_conserva_lo_leido(self):
        captura = ElmFalso({"03": None}).capturar()
        self.assertIsNotNone(captura["parada"])
        self.assertEqual(captura["intercambios"][-1]["comando"], "03")
        self.assertFalse(captura["intercambios"][-1]["completa"])


class Anonimizacion(unittest.TestCase):
    def comprobar(self, captura: dict, protocolo: str = "6") -> dict:
        limpia = cc.anonimizar(captura)
        self.assertEqual(leer_vin(respuesta_vin(limpia), protocolo), "WVWZZZDEM00000001")
        self.assertEqual(len(respuesta_vin(limpia)), len(respuesta_vin(captura)))
        self.assertNotIn(SECRETO.encode().hex().upper(), json.dumps(limpia))
        self.assertIsNone(cc.fallo_de_versionada(limpia))
        self.assertIsNotNone(cc.fallo_de_versionada(captura))
        self.assertIsNotNone(cc.fallo_de_versionada({**captura, "vin": "ficticio"}))
        return limpia

    def test_can(self):
        original = ElmFalso().capturar()
        limpia = self.comprobar(original)
        for antes, despues in zip(original["intercambios"], limpia["intercambios"]):
            if antes["comando"] != "0902":
                self.assertEqual(antes, despues)

    def test_can_con_espacios_y_desordenado(self):
        self.comprobar(ElmFalso(vin=vin_can(espacios=True)[::-1]).capturar())

    def test_can_dos_centralitas_mezcladas(self):
        mezcla = [t for par in zip(vin_can("7E8"), vin_can("7E9")) for t in par]
        limpia = cc.anonimizar(ElmFalso(vin=mezcla).capturar())
        respuesta = respuesta_vin(limpia)
        for ecu in ("7E8", "7E9"):
            self.assertEqual(leer_vin("\r".join(t for t in respuesta.split("\r") if t.startswith(ecu))), "WVWZZZDEM00000001")

    def test_can_de_29_bits(self):
        respuesta, reales = cc.sustituir_vin("\r".join(vin_can("18DAF110")) + "\r\r>", "7")
        self.assertEqual(reales, {VIN})
        self.assertNotIn(b"3456".hex(), respuesta)

    def test_clasico_recalcula_la_comprobacion(self):
        for metodo, dpn in ((cc.suma, "3"), (cc.crc_j1850, "2")):
            limpia = self.comprobar(ElmFalso(vin=vin_clasico(metodo), dpn=dpn, cambios={
                "0100": "486B104100800000006C",
            }).capturar(), "3")
            for texto in respuesta_vin(limpia).replace(">", "").split():
                octetos = list(bytes.fromhex(texto))
                self.assertEqual(metodo(octetos[:-1]), octetos[-1])

    def test_crc_j1850_conocido(self):
        # Valor de comprobación publicado de CRC-8/SAE-J1850.
        self.assertEqual(cc.crc_j1850(list(b"123456789")), 0x4B)

    def test_sin_vin(self):
        for respuesta in ("NO DATA", "7E8037F0911", "?"):
            limpia = cc.anonimizar(ElmFalso({"0902": respuesta}).capturar())
            self.assertEqual(limpia["vin"], "sin VIN")
            self.assertIsNone(cc.fallo_de_versionada(limpia))

    def test_lo_que_no_se_entiende_no_se_da_por_limpio(self):
        completas = vin_can()
        casos = {
            "falta la última trama": completas[:2],
            "cortada con el error pegado": [completas[0], completas[1] + " BUFFER FULL"],
            "cortada a mitad de byte": [completas[0], completas[1][:-1]],
            "trama repetida": [*completas, completas[1]],
            "sin cabeceras": ["014", "0:490201575657", "1:414141314B5A39", "2:57313233343536"],
            "no es un VIN": vin_can(vin="WVWAAA1KZ9W12345\x01"),
            "texto suelto": [*completas, "VIN " + VIN],
        }
        for caso, vin in casos.items():
            with self.subTest(caso), self.assertRaises(cc.NoAnonimizable) as contexto:
                cc.anonimizar(ElmFalso(vin=vin).capturar())
            self.assertNotIn(SECRETO[-6:], str(contexto.exception))

    def test_vin_en_otra_respuesta(self):
        captura = ElmFalso().capturar()
        captura["intercambios"][-3]["respuesta"] = vin_can()[2] + "\r\r>"
        with self.assertRaises(cc.NoAnonimizable):
            cc.anonimizar(captura)


class Archivos(unittest.TestCase):
    def test_solo_se_versiona_la_anonimizada(self):
        with tempfile.TemporaryDirectory() as carpeta:
            versionadas, brutas = Path(carpeta) / "v", Path(carpeta) / "b"
            captura = ElmFalso().capturar()
            ruta, motivo = cc.guardar(captura, versionadas, brutas)
            self.assertIsNone(motivo)
            self.assertEqual(ruta.name, "2026-12-22-coche-de-prueba-2012-clon.json")
            self.assertIsNone(cc.fallo_de_versionada(cc.leer(ruta)))
            self.assertFalse(brutas.exists())
            otra, _ = cc.guardar(captura, versionadas, brutas)
            self.assertNotEqual(ruta, otra)

            mala = ElmFalso(vin=vin_can()[:2]).capturar()
            ruta, motivo = cc.guardar(mala, versionadas, brutas)
            self.assertIsNotNone(motivo)
            self.assertEqual(ruta.parent, brutas)
            self.assertEqual(len(list(versionadas.iterdir())), 2)

    def test_la_descripcion_no_admite_matriculas_ni_vin(self):
        self.assertEqual(cc.comprobar_descripcion("Seat Ibiza 1.6 TDI 2012"), "Seat Ibiza 1.6 TDI 2012")
        for texto in ("Ibiza 1234 BCD", "Ibiza 1234bcd", "Golf M-1234-AB", VIN, " ", "x" * 81):
            with self.assertRaises(cc.ErrorCaptura):
                cc.comprobar_descripcion(texto)

    def test_archivos_que_no_son_capturas(self):
        for malo in ({}, {"version": 1}, {"version": 1, "vin": "ficticio", "protocolo": "6", "intercambios": [{}]}):
            self.assertIsNotNone(cc.fallo_de_versionada(malo))


if __name__ == "__main__":
    unittest.main()
