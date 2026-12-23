import Testing
@testable import ObdNucleo

@Suite("PID del servicio 01")
struct DecodificadorPIDTests {
    private func datos(_ linea: String, pid: UInt8) throws -> [UInt8] {
        let mensajes = try Ensamblador.mensajes([linea], protocolo: .can11bits500k)
        return try DecodificadorPID.datos(try #require(mensajes.first), pid: pid)
    }

    @Test func pidsAdmitidos() throws {
        let admitidos = try DecodificadorPID.pidsAdmitidos(base: 0x00, try datos("7E8064100BE3FA81300", pid: 0x00))
        // BE: 01 03 04 05 06 07 | 3F: 0B 0C 0D 0E 0F 10 | A8: 11 13 15 | 13: 1C 1F 20
        #expect(admitidos == [0x01, 0x03, 0x04, 0x05, 0x06, 0x07, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10,
                              0x11, 0x13, 0x15, 0x1C, 0x1F, 0x20])
    }

    @Test func pidsAdmitidosDelUltimoBloqueNoDesbordan() throws {
        let admitidos = try DecodificadorPID.pidsAdmitidos(base: 0xE0, [0xFF, 0xFF, 0xFF, 0xFF])
        #expect(admitidos.count == 31)
        #expect(admitidos.contains(0xFF))
    }

    @Test func respuestaDeOtroPID() {
        #expect(throws: ErrorRespuesta.pidInesperado) {
            try datos("7E804410C1AF8", pid: 0x0D)
        }
    }

    @Test func datosCongelados() throws {
        let mensaje = MensajeECU(ecu: "7E8", datos: [0x42, 0x0C, 0x00, 0x1F, 0x40])
        #expect(try DecodificadorPID.datosCongelados(mensaje, pid: 0x0C, trama: 0) == [0x1F, 0x40])
        #expect(throws: ErrorRespuesta.pidInesperado) {
            try DecodificadorPID.datosCongelados(mensaje, pid: 0x0D, trama: 0)
        }
        #expect(throws: ErrorRespuesta.pidInesperado) {
            try DecodificadorPID.datosCongelados(mensaje, pid: 0x0C, trama: 1)
        }
        // Una respuesta del servicio 01 no vale: son datos de ahora, no de cuando falló.
        #expect(throws: ErrorRespuesta.servicioInesperado) {
            try DecodificadorPID.datosCongelados(MensajeECU(ecu: "7E8", datos: [0x41, 0x0C, 0x1F, 0x40]), pid: 0x0C, trama: 0)
        }
        #expect(throws: ErrorRespuesta.servicioInesperado) {
            try DecodificadorPID.datosCongelados(MensajeECU(ecu: "7E8", datos: [0x42, 0x0C]), pid: 0x0C, trama: 0)
        }
    }

    @Test func gasolinaConTestigoYEvaporacionSinCompletar() throws {
        // A 83: testigo y 3 códigos | B 07: chispa, comunes admitidos y completos
        // C 65: catalizador, evaporación, sonda y calentador | D 04: evaporación sin completar
        let estado = try DecodificadorPID.estadoDiagnostico(try datos("7E8064101830765 04".filter { $0 != " " }, pid: 0x01))
        #expect(estado.testigoEncendido)
        #expect(estado.numeroCodigos == 3)
        #expect(estado.encendido == .chispa)
        #expect(estado.monitores.map(\.monitor) == [
            .fallosEncendido, .sistemaCombustible, .componentes,
            .catalizador, .evaporacion, .sondaLambda, .calentadorSondaLambda,
        ])
        #expect(estado.pendientes == [.evaporacion])
    }

    @Test func dieselConFiltroDeParticulasSinCompletar() throws {
        // A 00: sin testigo | B 0F: compresión, comunes admitidos | C E3: NMHC, NOx, gases, FAP y EGR | D 40: FAP
        let estado = try DecodificadorPID.estadoDiagnostico([0x00, 0x0F, 0xE3, 0x40])
        #expect(!estado.testigoEncendido)
        #expect(estado.numeroCodigos == 0)
        #expect(estado.encendido == .compresion)
        #expect(estado.monitores.map(\.monitor) == [
            .fallosEncendido, .sistemaCombustible, .componentes,
            .catalizadorNMHC, .nox, .sensorGasesEscape, .filtroParticulas, .egr,
        ])
        #expect(estado.pendientes == [.filtroParticulas])
    }

    @Test func monitorComunSinCompletar() throws {
        // B 27: chispa, comunes admitidos y sistema de combustible sin completar (bit 5)
        let estado = try DecodificadorPID.estadoDiagnostico([0x00, 0x27, 0x00, 0x00])
        #expect(estado.pendientes == [.sistemaCombustible])
    }

    @Test func formulas() throws {
        #expect(try DecodificadorPID.revoluciones(try datos("7E804410C1AF8", pid: 0x0C)) == 1726)
        #expect(try DecodificadorPID.velocidad(try datos("7E803410D32", pid: 0x0D)) == 50)
        #expect(try DecodificadorPID.temperaturaRefrigerante([0x7B]) == 83)
        #expect(try DecodificadorPID.cargaMotor([0xFF]) == 100)
        #expect(try DecodificadorPID.kilometros([0x01, 0x2C]) == 300)
        #expect(try DecodificadorPID.minutos([0x00, 0x05]) == 5)
        #expect(try DecodificadorPID.tensionModulo([0x30, 0xD4]) == 12.5)
        #expect(try DecodificadorPID.odometro([0x00, 0x01, 0xE2, 0x40]) == 12345.6)
    }

    @Test func faltanBytes() {
        #expect(throws: ErrorRespuesta.longitudInvalida) { try DecodificadorPID.revoluciones([0x1A]) }
        #expect(throws: ErrorRespuesta.longitudInvalida) { try DecodificadorPID.velocidad([]) }
        #expect(throws: ErrorRespuesta.longitudInvalida) { try DecodificadorPID.odometro([0x00, 0x01, 0xE2]) }
        #expect(throws: ErrorRespuesta.longitudInvalida) { try DecodificadorPID.estadoDiagnostico([0x00, 0x07, 0x00]) }
    }
}
