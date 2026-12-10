import Testing
@testable import ObdNucleo

@Suite("Ensamblado de tramas")
struct EnsambladorTests {
    @Test func tramaUnicaCANDescartaElRelleno() throws {
        let mensajes = try Ensamblador.mensajes(["7E8064100BE3FA81300"], protocolo: .can11bits500k)
        #expect(mensajes == [MensajeECU(ecu: "7E8", datos: [0x41, 0x00, 0xBE, 0x3F, 0xA8, 0x13])])
    }

    @Test func variasCentralitasEnCAN() throws {
        let mensajes = try Ensamblador.mensajes(["7E806430204200133", "7E9024300"], protocolo: .can11bits500k)
        #expect(mensajes.map(\.ecu) == ["7E8", "7E9"])
        #expect(mensajes[1].datos == [0x43, 0x00])
    }

    @Test func cabeceraDe29Bits() throws {
        let mensajes = try Ensamblador.mensajes(["18DAF11003410D32"], protocolo: .can29bits500k)
        #expect(mensajes == [MensajeECU(ecu: "18DAF110", datos: [0x41, 0x0D, 0x32])])
    }

    @Test func mensajeEnVariasTramas() throws {
        let mensajes = try Ensamblador.mensajes(VectoresPrueba.vinCAN, protocolo: .can11bits500k)
        #expect(mensajes.count == 1)
        #expect(mensajes[0].datos.count == 0x14)
        #expect(Array(mensajes[0].datos.prefix(3)) == [0x49, 0x02, 0x01])
    }

    @Test func tramasDeDosCentralitasIntercaladas() throws {
        let lineas = [
            "7E81014490201575657",
            "7E91014490201575657",
            "7E8215A5A5A314A5A58",
            "7E9215A5A5A314A5A58",
            "7E82257303030303031",
            "7E92257303030303031",
        ]
        let mensajes = try Ensamblador.mensajes(lineas, protocolo: .can11bits500k)
        #expect(mensajes.map(\.ecu) == ["7E8", "7E9"])
        #expect(mensajes.allSatisfy { $0.datos.count == 0x14 })
    }

    @Test func tramaConsecutivaSinPrimeraTrama() {
        #expect(throws: ErrorTrama.secuenciaInvalida) {
            try Ensamblador.mensajes(["7E8215A5A5A314A5A58"], protocolo: .can11bits500k)
        }
    }

    @Test func secuenciaSaltada() {
        #expect(throws: ErrorTrama.secuenciaInvalida) {
            try Ensamblador.mensajes(["7E81014490201575657", "7E82257303030303031"], protocolo: .can11bits500k)
        }
    }

    @Test func mensajeSinTerminar() {
        #expect(throws: ErrorTrama.mensajeIncompleto) {
            try Ensamblador.mensajes(["7E81014490201575657", "7E8215A5A5A314A5A58"], protocolo: .can11bits500k)
        }
    }

    @Test func longitudMayorQueLosBytes() {
        #expect(throws: ErrorTrama.longitudInvalida) {
            try Ensamblador.mensajes(["7E80641"], protocolo: .can11bits500k)
        }
    }

    @Test(arguments: ["7E", "7E8", "7E80", "7E8XX", "7E8F041"])
    func lineasCANInvalidas(linea: String) {
        #expect(throws: (any Error).self) {
            try Ensamblador.mensajes([linea], protocolo: .can11bits500k)
        }
    }

    @Test func protocoloClasicoQuitaCabeceraYChecksum() throws {
        let mensajes = try Ensamblador.mensajes(["486B10410D32A1"], protocolo: .iso9141)
        #expect(mensajes == [MensajeECU(ecu: "486B10", datos: [0x41, 0x0D, 0x32])])
    }

    @Test func protocoloClasicoDemasiadoCorto() {
        #expect(throws: ErrorTrama.lineaInvalida) {
            try Ensamblador.mensajes(["486B10A1"], protocolo: .kwp2000Rapido)
        }
    }
}
