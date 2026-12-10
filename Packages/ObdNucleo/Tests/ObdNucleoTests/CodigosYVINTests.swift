import Testing
@testable import ObdNucleo

@Suite("Códigos de avería y VIN")
struct CodigosYVINTests {
    @Test(arguments: [
        (UInt8(0x04), UInt8(0x20), "P0420"),
        (0x01, 0x33, "P0133"),
        (0x41, 0x23, "C0123"),
        (0x81, 0x23, "B0123"),
        (0xC1, 0x23, "U0123"),
        (0x35, 0x10, "P3510"),
        (0x2A, 0xBC, "P2ABC"),
    ])
    func decodificaLosDosBytes(alto: UInt8, bajo: UInt8, esperado: String) {
        #expect(CodigoAveria(alto, bajo)?.texto == esperado)
    }

    @Test(arguments: ["P0420", "C0123", "B0123", "U0100", "P3510", "P2ABC", "U3FFF"])
    func losBytesDeUnCodigoVuelvenAlMismoCodigo(texto: String) throws {
        let codigo = try #require(CodigoAveria(texto: texto))
        let bytes = codigo.bytes
        #expect(bytes.count == 2)
        #expect(CodigoAveria(bytes[0], bytes[1]) == codigo)
    }

    @Test func ceroEsRellenoYNoUnCodigo() {
        #expect(CodigoAveria(0x00, 0x00) == nil)
    }

    @Test(arguments: ["P0420", "p0420", "U3FFF"])
    func aceptaTextosValidos(texto: String) {
        #expect(CodigoAveria(texto: texto) != nil)
    }

    @Test(arguments: ["P420", "X0420", "P4420", "P04G0", "P04200", ""])
    func rechazaTextosInvalidos(texto: String) {
        #expect(CodigoAveria(texto: texto) == nil)
    }

    @Test func codigosEnCANPorCentralita() throws {
        let mensajes = try Ensamblador.mensajes(["7E806430204200133", "7E9024300"], protocolo: .can11bits500k)
        let resultado = try LectorCodigos.codigos(mensajes, servicio: 0x03, protocolo: .can11bits500k)
        #expect(resultado.map(\.ecu) == ["7E8", "7E9"])
        #expect(resultado[0].codigos.map(\.texto) == ["P0420", "P0133"])
        #expect(resultado[1].codigos.isEmpty)
    }

    @Test func codigosEnProtocoloClasicoSinRellenoNiRepetidos() throws {
        let lineas = ["486B104301330420000000", "486B104301330000000000"]
        let mensajes = try Ensamblador.mensajes(lineas, protocolo: .iso9141)
        let resultado = try LectorCodigos.codigos(mensajes, servicio: 0x03, protocolo: .iso9141)
        #expect(resultado.count == 1)
        #expect(resultado[0].codigos.map(\.texto) == ["P0133", "P0420"])
    }

    @Test func codigosPendientesEsperanLaRespuesta47() throws {
        let mensajes = try Ensamblador.mensajes(["7E806430204200133"], protocolo: .can11bits500k)
        #expect(throws: ErrorRespuesta.servicioInesperado) {
            try LectorCodigos.codigos(mensajes, servicio: 0x07, protocolo: .can11bits500k)
        }
    }

    @Test func numeroDeCodigosMayorQueLosBytes() {
        let mensajes = [MensajeECU(ecu: "7E8", datos: [0x43, 0x03, 0x04, 0x20])]
        #expect(throws: ErrorRespuesta.longitudInvalida) {
            try LectorCodigos.codigos(mensajes, servicio: 0x03, protocolo: .can11bits500k)
        }
    }

    @Test func soloServiciosDeCodigos() {
        #expect(throws: ErrorRespuesta.servicioInesperado) {
            try LectorCodigos.codigos([], servicio: 0x04, protocolo: .can11bits500k)
        }
    }

    @Test func vinEnCAN() throws {
        let mensajes = try Ensamblador.mensajes(VectoresPrueba.vinCAN, protocolo: .can11bits500k)
        let vin = try LectorVIN.vin(mensajes, protocolo: .can11bits500k)
        #expect(vin.valor == VectoresPrueba.vinEsperado)
    }

    @Test func vinEnProtocoloClasicoDesordenado() throws {
        let mensajes = try Ensamblador.mensajes(VectoresPrueba.vinClasico, protocolo: .iso9141)
        let vin = try LectorVIN.vin(mensajes, protocolo: .iso9141)
        #expect(vin.valor == VectoresPrueba.vinEsperado)
    }

    @Test func elVINNoSaleEnteroEnLasDescripciones() throws {
        let vin = try #require(VIN(VectoresPrueba.vinEsperado))
        #expect(vin.description == "WVW***********001")
        #expect(String(describing: vin) == "WVW***********001")
        #expect(String(reflecting: vin) == "WVW***********001")
        #expect(!"\(vin)".contains("ZZZ1JZX"))
    }

    @Test(arguments: ["WVWZZZ1JZXW00000", "WVWZZZ1JZXW0000011", "WVWZZZ1JZOW000001", "WVWZZZ1JZXW00000-"])
    func rechazaVINInvalidos(texto: String) {
        #expect(VIN(texto) == nil)
    }

    @Test func vinConBasuraDaError() {
        let mensajes = [MensajeECU(ecu: "7E8", datos: [0x49, 0x02, 0x01, 0xFF, 0xFE, 0x41])]
        #expect(throws: ErrorRespuesta.vinInvalido) {
            try LectorVIN.vin(mensajes, protocolo: .can11bits500k)
        }
    }
}
