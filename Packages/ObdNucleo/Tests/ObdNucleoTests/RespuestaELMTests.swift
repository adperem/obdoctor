import Testing
@testable import ObdNucleo

@Suite("Respuestas del ELM327")
struct RespuestaELMTests {
    @Test func quitaBusquedaPromptYEspacios() throws {
        let lineas = try RespuestaELM.lineasDeDatos("SEARCHING...\r7E8 06 41 00 BE 3F A8 13 00 \r\r>", comandoEnviado: "0100")
        #expect(lineas == ["7E8064100BE3FA81300"])
    }

    @Test func quitaElEco() throws {
        let lineas = try RespuestaELM.lineasDeDatos("010C\r7E8 04 41 0C 1A F8\r\r>", comandoEnviado: "010C")
        #expect(lineas == ["7E804410C1AF8"])
    }

    @Test func admiteRetornoDeCarroYSaltoDeLinea() throws {
        let lineas = try RespuestaELM.lineasDeDatos("SEARCHING...\r\n7E8 03 41 0D 32\r\n\r\n>", comandoEnviado: "010D")
        #expect(lineas == ["7E803410D32"])
    }

    @Test func quitaElInicioDelBusClasico() throws {
        let lineas = try RespuestaELM.lineasDeDatos("BUS INIT: ...OK\r48 6B 10 41 0D 32 00\r\r>", comandoEnviado: "010D")
        #expect(lineas == ["486B10410D3200"])
    }

    @Test(arguments: [
        ("NO DATA\r\r>", ErrorELM.sinDatos),
        ("?\r\r>", .comandoDesconocido),
        ("UNABLE TO CONNECT\r\r>", .noConecta),
        ("BUS INIT: ...ERROR\r\r>", .errorBus),
        ("CAN ERROR\r\r>", .errorBus),
        ("7E8 06 41 00 BE <DATA ERROR\r\r>", .errorBus),
        ("BUFFER FULL\r\r>", .bufferLleno),
        ("7E8 10 14 49 02 01 BUFFER FULL\r\r>", .bufferLleno),
        ("ERR94\r\r>", .errorBus),
        ("BUS BUSY\r\r>", .errorBus),
        ("STOPPED\r\r>", .detenido),
        ("LV RESET\r\r>", .detenido),
        ("7E8 06 41 00 GZ\r\r>", .respuestaInvalida),
        ("\r\r>", .sinRespuesta),
    ])
    func traduceLosErroresDelAdaptador(bruto: String, esperado: ErrorELM) {
        #expect(throws: esperado) {
            try RespuestaELM.lineasDeDatos(bruto, comandoEnviado: "0100")
        }
    }

    @Test func ignoraLosBytesNulosEspurios() throws {
        let lineas = try RespuestaELM.lineasDeDatos("\07E8 03 41 0D\0 32\r\0\r>", comandoEnviado: "010D")
        #expect(lineas == ["7E803410D32"])
    }

    @Test func rechazaRespuestasEnormes() {
        let enorme = String(repeating: "41 00 ", count: 2000)
        #expect(throws: ErrorELM.respuestaDemasiadoLarga) {
            try RespuestaELM.lineasDeDatos(enorme, comandoEnviado: "0100")
        }
    }

    @Test func leeLaVersionTrasElReinicio() throws {
        #expect(try RespuestaELM.textoAT("ATZ\r\r\rELM327 v1.5\r\r>", comandoEnviado: "ATZ") == "ELM327 v1.5")
    }

    @Test func leeLaTension() throws {
        let texto = try RespuestaELM.textoAT("12.6V\r\r>", comandoEnviado: "ATRV")
        #expect(RespuestaELM.tension(texto) == 12.6)
        #expect(RespuestaELM.tension("ABC") == nil)
        #expect(RespuestaELM.tension("99V") == nil)
    }

    @Test func comandoATDesconocido() {
        #expect(throws: ErrorELM.comandoDesconocido) {
            try RespuestaELM.textoAT("?\r\r>", comandoEnviado: "ATDPN")
        }
    }

    @Test(arguments: [
        ("A6", Protocolo.can11bits500k),
        ("6", .can11bits500k),
        ("A7", .can29bits500k),
        ("3", .iso9141),
        ("A5", .kwp2000Rapido),
        (" 2 ", .sae1850VPW),
    ])
    func reconoceElProtocolo(texto: String, esperado: Protocolo) {
        #expect(Protocolo(respuestaDPN: texto) == esperado)
    }

    @Test(arguments: ["A", "AA", "B", "C", "0", "", "A66"])
    func rechazaProtocolosNoAdmitidos(texto: String) {
        #expect(Protocolo(respuestaDPN: texto) == nil)
    }
}
