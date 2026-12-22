import Foundation
import ObdNucleo
import ObdTransporte
import SimuladorELM
import Testing

@Suite("Canal serie")
struct CanalSerieTests {
    private func comando(_ c: Comando) throws -> ComandoAutorizado {
        try ListaBlanca.autorizar(c, ahora: Date())
    }

    @Test(arguments: [1, 20, 185])
    func escaneoCompletoConRespuestasTroceadas(tamano: Int) async throws {
        let (canal, enlace) = EnlaceSimulado.crear(tamanoTrozo: tamano)
        let escaner = Escaner(canal: canal)
        let informacion = try await escaner.conectar()
        #expect(informacion.protocolo == .can11bits500k)
        let resultado = try await escaner.escanear()
        #expect(resultado.almacenados.first?.codigos.map(\.texto) == ["P0420"])
        #expect(resultado.vin?.valor == "VSSZZZ5FZDEM00001")
        #expect(await enlace.solapes == 0)
    }

    /// El borrado por el mismo camino que con un adaptador real, no por el canal simulado.
    @Test func borradoConfirmadoPorElCanalSerie() async throws {
        let (canal, enlace) = EnlaceSimulado.crear(coche: CocheSimulado.gasolinaConP0420.conMotorParado())
        let escaner = Escaner(canal: canal)
        _ = try await escaner.conectar()
        let codigos = try await escaner.escanear().codigosBorrables
        try await escaner.borrarCodigos(ConfirmacionBorrado(momento: Date(), codigosMostrados: codigos))
        #expect(await enlace.escrituras.suffix(3) == ["010C\r", "010D\r", "04\r"])
        let despues = try await escaner.escanear()
        #expect(despues.codigosBorrables.isEmpty)
    }

    @Test func respuestaQueLlegaDuranteLaEscritura() async throws {
        let (canal, _) = EnlaceSimulado.crear(tamanoTrozo: 20, diferido: false)
        let respuesta = try await canal.enviar(comando(.reiniciar), tiempoMaximo: .seconds(1))
        #expect(respuesta.contains("ELM327"))
        #expect(respuesta.hasSuffix(">"))
    }

    @Test func cadaComandoAcabaEnRetornoDeCarro() async throws {
        let (canal, enlace) = EnlaceSimulado.crear()
        _ = try await canal.enviar(comando(.version), tiempoMaximo: .seconds(1))
        #expect(await enlace.escrituras == ["ATI\r"])
    }

    @Test func tiempoAgotadoSiElAdaptadorNoContesta() async throws {
        let (canal, enlace) = EnlaceSimulado.crear()
        await enlace.dejarDeResponder()
        await #expect(throws: ErrorCanal.tiempoAgotado) {
            try await canal.enviar(comando(.version), tiempoMaximo: .milliseconds(50))
        }
        // El canal sigue sirviendo cuando el adaptador vuelve.
        await enlace.volverAResponder()
        let respuesta = try await canal.enviar(comando(.version), tiempoMaximo: .seconds(1))
        #expect(respuesta.contains("ELM327"))
    }

    @Test func laDesconexionCortaLaEsperaYLasSiguientes() async throws {
        let (canal, enlace) = EnlaceSimulado.crear()
        _ = try await canal.enviar(comando(.version), tiempoMaximo: .seconds(1))
        await enlace.dejarDeResponder()
        let version = try comando(.version)
        let peticion = Task { () async -> ErrorCanal? in
            do throws(ErrorCanal) {
                _ = try await canal.enviar(version, tiempoMaximo: .seconds(30))
                return nil
            } catch {
                return error
            }
        }
        try await Task.sleep(for: .milliseconds(50))
        await enlace.cortar()
        #expect(await peticion.value == .desconectado)
        await #expect(throws: ErrorCanal.desconectado) {
            try await canal.enviar(comando(.version), tiempoMaximo: .seconds(1))
        }
        #expect(await canal.estaCerrado)
    }

    @Test func cerrarDesdeLaApp() async throws {
        let (canal, _) = EnlaceSimulado.crear()
        await canal.cerrar()
        await #expect(throws: ErrorCanal.desconectado) {
            try await canal.enviar(comando(.version), tiempoMaximo: .seconds(1))
        }
    }

    @Test func unaSolaPeticionEnVueloAunqueLleguenVariasALaVez() async throws {
        let (canal, enlace) = EnlaceSimulado.crear(tamanoTrozo: 1)
        _ = try await canal.enviar(comando(.reiniciar), tiempoMaximo: .seconds(1))
        _ = try await canal.enviar(comando(.ecoDesactivado), tiempoMaximo: .seconds(1))
        let comandos = try [comando(.version), comando(.tensionBateria), comando(.version), comando(.tensionBateria)]
        let respuestas = try await withThrowingTaskGroup(of: String.self) { grupo in
            for c in comandos {
                grupo.addTask { try await canal.enviar(c, tiempoMaximo: .seconds(2)) }
            }
            var todas: [String] = []
            for try await r in grupo { todas.append(r) }
            return todas
        }
        #expect(respuestas.count == 4)
        #expect(respuestas.allSatisfy { $0.hasSuffix(">") })
        #expect(respuestas.filter { $0.contains("ELM327") }.count == 2)
        #expect(respuestas.filter { $0.contains("V") && !$0.contains("ELM") }.count == 2)
        #expect(await enlace.solapes == 0)
    }

    @Test func bytesSueltosSinPeticionSeDescartan() async throws {
        let (canal, enlace) = EnlaceSimulado.crear()
        _ = try await canal.enviar(comando(.version), tiempoMaximo: .seconds(1))
        await enlace.emitir("LV RESET\r\r>")
        try await Task.sleep(for: .milliseconds(20))
        let respuesta = try await canal.enviar(comando(.version), tiempoMaximo: .seconds(1))
        #expect(respuesta.contains("ELM327"))
        #expect(!respuesta.contains("LV RESET"))
    }

    @Test func respuestaInterminableDaError() async throws {
        let (flujo, continuacion) = AsyncStream.makeStream(of: [UInt8].self)
        let canal = CanalSerie(enlace: EnlaceQueInunda(salida: continuacion), entrada: flujo, limite: 256)
        await #expect(throws: ErrorCanal.respuestaDemasiadoLarga) {
            try await canal.enviar(comando(.version), tiempoMaximo: .seconds(2))
        }
    }
}

/// Un adaptador averiado que responde sin parar y sin prompt.
private struct EnlaceQueInunda: EnlaceSerie {
    let salida: AsyncStream<[UInt8]>.Continuation

    func escribir(_ bytes: [UInt8]) async throws(ErrorCanal) {
        for _ in 0..<40 {
            salida.yield(Array(repeating: UInt8(ascii: "4"), count: 20))
        }
    }
}
