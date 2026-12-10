import ObdTransporte
import Testing

@Suite("Acumulador de respuestas")
struct AcumuladorTests {
    static let respuesta = "7E8 06 41 00 BE 3F A8 13\r7E9 06 41 00 98 18 80 01\r\r>"

    @Test(arguments: [1, 2, 7, 20, 185, 512])
    func juntaLaRespuestaPartidaEnTrozos(tamano: Int) {
        var acumulador = AcumuladorRespuesta()
        var completas: [String] = []
        for trozo in Troceador.trozos(Array(Self.respuesta.utf8), maximo: tamano) {
            if case .completa(let texto) = acumulador.anadir(trozo) {
                completas.append(texto)
            }
        }
        #expect(completas == [Self.respuesta])
        #expect(acumulador.estaVacio)
    }

    @Test func noTerminaHastaElPrompt() {
        var acumulador = AcumuladorRespuesta()
        #expect(acumulador.anadir(Array("41 0D 32\r\r".utf8)) == .incompleta)
        #expect(acumulador.anadir(Array(">".utf8)) == .completa("41 0D 32\r\r>"))
    }

    @Test func descartaLosBytesNulos() {
        var acumulador = AcumuladorRespuesta()
        #expect(acumulador.anadir([0, 0x34, 0x31, 0, 0x0D, 0x3E, 0]) == .completa("41\r>"))
    }

    @Test func guardaLoQueLlegaTrasElPrompt() {
        var acumulador = AcumuladorRespuesta()
        #expect(acumulador.anadir(Array("OK\r>ELM".utf8)) == .completa("OK\r>"))
        #expect(!acumulador.estaVacio)
        #expect(acumulador.anadir(Array("327\r>".utf8)) == .completa("ELM327\r>"))
    }

    @Test func noCreceSinLimiteSinPrompt() {
        var acumulador = AcumuladorRespuesta(limite: 64)
        var resultado = AcumuladorRespuesta.Resultado.incompleta
        for _ in 0..<10 where resultado == .incompleta {
            resultado = acumulador.anadir(Array(repeating: UInt8(ascii: "A"), count: 20))
        }
        #expect(resultado == .demasiadoLarga)
        #expect(acumulador.estaVacio)
        // Después de descartar, la siguiente respuesta se lee bien.
        #expect(acumulador.anadir(Array("OK\r>".utf8)) == .completa("OK\r>"))
    }

    @Test func losBytesNoASCIINoCuelganNada() {
        var acumulador = AcumuladorRespuesta()
        guard case .completa(let texto) = acumulador.anadir([0x34, 0xFF, 0xC3, 0x0D, 0x3E]) else {
            Issue.record("debería estar completa")
            return
        }
        #expect(texto.hasSuffix(">"))
    }
}

@Suite("Troceado de escrituras")
struct TroceadorTests {
    @Test func trocea20Bytes() {
        let bytes = Array(0..<45).map(UInt8.init)
        let trozos = Troceador.trozos(bytes, maximo: 20)
        #expect(trozos.map(\.count) == [20, 20, 5])
        #expect(trozos.flatMap { $0 } == bytes)
    }

    @Test func trocea185Bytes() {
        let bytes = [UInt8](repeating: 0x41, count: 400)
        #expect(Troceador.trozos(bytes, maximo: 185).map(\.count) == [185, 185, 30])
    }

    @Test func unComandoCortoVaEnUnSoloTrozo() {
        #expect(Troceador.trozos(Array("0902\r".utf8), maximo: 20).count == 1)
    }

    @Test func tamanoInvalidoUsaElMinimo() {
        let bytes = [UInt8](repeating: 0x41, count: 30)
        #expect(Troceador.trozos(bytes, maximo: 0).map(\.count) == [20, 10])
        #expect(Troceador.trozos([], maximo: 20).isEmpty)
    }

    @Test func conRespuestaTomaElMinimoDeLosDos() {
        #expect(Troceador.tamanoTrozo(tipo: .conRespuesta, conRespuesta: 512, sinRespuesta: 182) == 182)
        #expect(Troceador.tamanoTrozo(tipo: .conRespuesta, conRespuesta: 512, sinRespuesta: 0) == 512)
        #expect(Troceador.tamanoTrozo(tipo: .sinRespuesta, conRespuesta: 512, sinRespuesta: 182) == 182)
        #expect(Troceador.tamanoTrozo(tipo: .sinRespuesta, conRespuesta: 512, sinRespuesta: 0) == 20)
    }
}

@Suite("Perfiles de adaptador Bluetooth LE")
struct PerfilBLETests {
    @Test(arguments: [
        (PropiedadesCaracteristica(), TipoEscritura?.none),
        ([.escribe], .conRespuesta),
        ([.escribeSinRespuesta], .sinRespuesta),
        ([.escribe, .escribeSinRespuesta], .conRespuesta),
    ] as [(PropiedadesCaracteristica, TipoEscritura?)])
    func tipoDeEscrituraSegunLasPropiedades(propiedades: PropiedadesCaracteristica, esperado: TipoEscritura?) {
        #expect(TipoEscritura.elegir(propiedades) == esperado)
    }

    @Test func encuentraElPerfilAunqueVengaEnMinusculas() {
        #expect(PerfilBLE.perfil(paraServicio: "fff0")?.notificacion == "FFF1")
        #expect(PerfilBLE.perfil(paraServicio: "180A") == nil)
    }

    @Test func perfilConUnaSolaCaracteristica() throws {
        let perfil = try #require(PerfilBLE.perfil(paraServicio: "FFE0"))
        let configuracion = perfil.configuracion(caracteristicas: [
            CaracteristicaDescubierta(uuid: "ffe1", propiedades: [.notifica, .escribeSinRespuesta]),
        ])
        #expect(configuracion?.tipoEscritura == .sinRespuesta)
    }

    @Test func perfilConDosCaracteristicas() throws {
        let perfil = try #require(PerfilBLE.perfil(paraServicio: "FFF0"))
        let configuracion = perfil.configuracion(caracteristicas: [
            CaracteristicaDescubierta(uuid: "FFF1", propiedades: [.notifica]),
            CaracteristicaDescubierta(uuid: "FFF2", propiedades: [.escribe, .escribeSinRespuesta]),
        ])
        #expect(configuracion?.tipoEscritura == .conRespuesta)
    }

    @Test func sinNotificacionNoSirve() throws {
        let perfil = try #require(PerfilBLE.perfil(paraServicio: "FFF0"))
        #expect(perfil.configuracion(caracteristicas: [
            CaracteristicaDescubierta(uuid: "FFF1", propiedades: [.escribe]),
            CaracteristicaDescubierta(uuid: "FFF2", propiedades: [.escribe]),
        ]) == nil)
    }

    @Test func sinEscrituraNoSirve() throws {
        let perfil = try #require(PerfilBLE.perfil(paraServicio: "18F0"))
        #expect(perfil.configuracion(caracteristicas: [
            CaracteristicaDescubierta(uuid: "2AF0", propiedades: [.notifica]),
            CaracteristicaDescubierta(uuid: "2AF1", propiedades: [.notifica]),
        ]) == nil)
    }

    @Test func losServiciosNoSeRepiten() {
        #expect(Set(PerfilBLE.servicios).count == PerfilBLE.servicios.count)
    }
}
