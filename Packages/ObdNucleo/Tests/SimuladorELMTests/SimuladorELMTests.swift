import Foundation
import ObdNucleo
@testable import SimuladorELM
import Testing

@Suite("Simulador de ELM327: formato del adaptador")
struct FormatoSimuladorTests {
    @Test func ecoYReinicio() {
        var simulador = SimuladorELM327(coche: .gasolinaConP0420)
        #expect(simulador.procesar("ATZ\r") == "ATZ\r\rELM327 v1.5\r\r>")
        #expect(simulador.procesar("ATE0\r") == "ATE0\rOK\r\r>")
        #expect(simulador.procesar("ATI\r") == "ELM327 v1.5\r\r>")
    }

    @Test func buscaElProtocoloSoloLaPrimeraVez() {
        var simulador = SimuladorELM327(coche: .gasolinaConP0420)
        _ = simulador.procesar("ATE0\r")
        // Responden el motor y el cambio; sin cabeceras no se sabe quién es quién.
        #expect(simulador.procesar("010D\r") == "SEARCHING...\r41 0D 00\r41 0D 00\r\r>")
        #expect(simulador.procesar("010D\r") == "41 0D 00\r41 0D 00\r\r>")
    }

    @Test func variasTramasSinCabeceras() {
        var simulador = SimuladorELM327(coche: .gasolinaConP0420)
        _ = simulador.procesar("ATE0\r")
        let esperado = "SEARCHING...\r014\r0: 49 02 01 56 53 53\r1: 5A 5A 5A 35 46 5A 44\r2: 45 4D 30 30 30 30 31\r\r>"
        #expect(simulador.procesar("0902\r") == esperado)
    }

    @Test func variasTramasConCabecerasYSinEspacios() {
        var simulador = SimuladorELM327(coche: .gasolinaConP0420)
        _ = simulador.procesar("ATE0\r")
        _ = simulador.procesar("ATH1\r")
        _ = simulador.procesar("ATS0\r")
        let esperado = "SEARCHING...\r7E81014490201565353\r7E8215A5A5A35465A44\r7E822454D303030303031\r\r>"
        #expect(simulador.procesar("0902\r") == esperado)
    }

    @Test func protocoloSinBuscarYEncontrado() {
        var simulador = SimuladorELM327(coche: .gasolinaConP0420)
        #expect(simulador.procesar("ATDPN\r").contains("A0"))
        _ = simulador.procesar("0100\r")
        #expect(simulador.procesar("ATDPN\r").contains("A6"))
    }

    @Test func loQueNoEntiendeOElCocheNoAdmite() {
        var simulador = SimuladorELM327(coche: .gasolinaConP0420)
        _ = simulador.procesar("ATE0\r")
        #expect(simulador.procesar("ATMA\r") == "?\r\r>")
        #expect(simulador.procesar("ZZ\r") == "?\r\r>")
        #expect(simulador.procesar("0801\r") == "SEARCHING...\rNO DATA\r\r>")
        #expect(simulador.procesar("0160\r") == "NO DATA\r\r>")
    }

    @Test func unRetornoRepiteElUltimoComando() {
        var simulador = SimuladorELM327(coche: .gasolinaConP0420)
        _ = simulador.procesar("010D\r")
        _ = simulador.procesar("\r")
        #expect(simulador.comandosRecibidos == ["010D", "010D"])
    }

    @Test func mapaDelUltimoBloqueDePIDs() {
        #expect(SimuladorELM327.mapaPIDs(base: 0xE0, claves: [0xFF]) == [0x00, 0x00, 0x00, 0x02])
        #expect(SimuladorELM327.mapaPIDs(base: 0x00, claves: [0x01, 0x21]) == [0x80, 0x00, 0x00, 0x01])
    }
}

@Suite("Simulador de ELM327: escaneo de extremo a extremo")
struct EscaneoSimuladoTests {
    @Test func arranqueEnCAN() throws {
        var banco = Banco(.gasolinaConP0420)
        let version = try banco.iniciar()
        #expect(version == "ELM327 v1.5")
        #expect(banco.protocolo == .can11bits500k)
        let tension = try banco.at(.tensionBateria)
        #expect(RespuestaELM.tension(tension) == 12.6)
    }

    @Test func sinContactoNoConecta() throws {
        var coche = CocheSimulado.gasolinaConP0420
        coche.contactoPuesto = false
        var banco = Banco(coche)
        _ = try banco.at(.reiniciar)
        #expect(throws: ErrorELM.noConecta) {
            try banco.lineas(.datosActuales(pid: 0x00))
        }
    }

    @Test func pidsAdmitidosPorBloques() throws {
        var banco = Banco(.gasolinaConP0420)
        try banco.iniciar()
        let bloque00 = try DecodificadorPID.pidsAdmitidos(base: 0x00, try banco.datosPID(0x00))
        #expect(bloque00 == [0x01, 0x04, 0x05, 0x0C, 0x0D, 0x20])
        let bloque20 = try DecodificadorPID.pidsAdmitidos(base: 0x20, try banco.datosPID(0x20))
        #expect(bloque20 == [0x21, 0x31, 0x40])
        let bloque40 = try DecodificadorPID.pidsAdmitidos(base: 0x40, try banco.datosPID(0x40))
        #expect(bloque40 == [0x42, 0x4D, 0x4E])
        #expect(throws: ErrorELM.sinDatos) {
            try banco.lineas(.datosActuales(pid: 0x60))
        }
    }

    @Test func gasolinaConTestigo() throws {
        var banco = Banco(.gasolinaConP0420)
        try banco.iniciar()

        let estado = try DecodificadorPID.estadoDiagnostico(try banco.datosPID(0x01))
        #expect(estado.testigoEncendido)
        #expect(estado.numeroCodigos == 1)
        #expect(estado.pendientes.isEmpty)

        let almacenados = try banco.codigos(.codigosAlmacenados, servicio: 0x03)
        #expect(almacenados.map(\.ecu) == ["7E8", "7E9"])
        #expect(almacenados[0].codigos.map(\.texto) == ["P0420"])
        #expect(almacenados[1].codigos.isEmpty)

        let vin = try banco.vin()
        #expect(vin.valor == "VSSZZZ5FZDEM00001")

        let distancia = try DecodificadorPID.kilometros(try banco.datosPID(0x31))
        #expect(distancia == 4660)
        let revoluciones = try DecodificadorPID.revoluciones(try banco.datosPID(0x0C))
        #expect(revoluciones == 800)

        let congelados = try banco.mensajes(.datosCongelados(pid: 0x02, trama: 0x00))
        #expect(congelados.first?.datos == [0x42, 0x02, 0x00, 0x04, 0x20])
    }

    @Test func borrarDejaLaHuellaQueVeLaITV() throws {
        var banco = Banco(.gasolinaConP0420)
        try banco.iniciar()
        let mostrados = try banco.codigos(.codigosAlmacenados, servicio: 0x03).flatMap(\.codigos)
        let confirmacion = ConfirmacionBorrado(momento: banco.ahora, codigosMostrados: mostrados)
        let respuesta = try banco.mensajes(.borrarCodigos(confirmacion))
        #expect(respuesta.map(\.datos) == [[0x44], [0x44]])

        let almacenados = try banco.codigos(.codigosAlmacenados, servicio: 0x03)
        #expect(almacenados.allSatisfy { $0.codigos.isEmpty })
        let estado = try DecodificadorPID.estadoDiagnostico(try banco.datosPID(0x01))
        #expect(!estado.testigoEncendido)
        #expect(estado.numeroCodigos == 0)
        #expect(estado.pendientes == [.catalizador, .evaporacion, .sondaLambda, .calentadorSondaLambda])
        let distancia = try DecodificadorPID.kilometros(try banco.datosPID(0x31))
        #expect(distancia == 0)
        let minutos = try DecodificadorPID.minutos(try banco.datosPID(0x4E))
        #expect(minutos == 0)

        // El permanente sigue ahí: delata el borrado en la compraventa.
        let permanentes = try banco.codigos(.codigosPermanentes, servicio: 0x0A)
        #expect(permanentes[0].codigos.map(\.texto) == ["P0420"])
        #expect(throws: ErrorELM.sinDatos) {
            try banco.lineas(.datosCongelados(pid: 0x02, trama: 0x00))
        }
        #expect(banco.simulador.comandosRecibidos.filter { $0 == "04" }.count == 1)
    }

    @Test func dieselConRellenoCAN() throws {
        var banco = Banco(.dieselConFAP)
        try banco.iniciar()
        let estado = try DecodificadorPID.estadoDiagnostico(try banco.datosPID(0x01))
        #expect(estado.encendido == .compresion)
        #expect(estado.pendientes == [.filtroParticulas])
        let almacenados = try banco.codigos(.codigosAlmacenados, servicio: 0x03)
        #expect(almacenados[0].codigos.map(\.texto) == ["P2002"])
        let pendientes = try banco.codigos(.codigosPendientes, servicio: 0x07)
        #expect(pendientes[0].codigos.map(\.texto) == ["P2463"])
        let vin = try banco.vin()
        #expect(vin.valor == "VF1RFB00DEM000002")
    }

    @Test func muchosCodigosEnVariasTramasCAN() throws {
        var coche = CocheSimulado.gasolinaConP0420
        coche.centralitas[0].codigosAlmacenados = ["P0420", "P0171", "P0300", "U0100"].compactMap { CodigoAveria(texto: $0) }
        var banco = Banco(coche)
        try banco.iniciar()
        let codigos = try banco.codigos(.codigosAlmacenados, servicio: 0x03)
        #expect(codigos[0].codigos.map(\.texto) == ["P0420", "P0171", "P0300", "U0100"])
    }

    @Test func clasicoISO9141() throws {
        var banco = Banco(.clasicoISO9141)
        let version = try banco.iniciar()
        #expect(version == "ELM327 v2.1")
        #expect(banco.protocolo == .iso9141)
        let almacenados = try banco.codigos(.codigosAlmacenados, servicio: 0x03)
        #expect(almacenados[0].codigos.map(\.texto) == ["P0171"])
        let vin = try banco.vin()
        #expect(vin.valor == "VF7DEM00000000003")
        let tension = try banco.at(.tensionBateria)
        #expect(RespuestaELM.tension(tension) == 12.1)
    }

    @Test func muchosCodigosEnProtocoloClasico() throws {
        var coche = CocheSimulado.clasicoISO9141
        coche.centralitas[0].codigosAlmacenados = ["P0171", "P0300", "P0301", "P0420"].compactMap { CodigoAveria(texto: $0) }
        var banco = Banco(coche)
        try banco.iniciar()
        let codigos = try banco.codigos(.codigosAlmacenados, servicio: 0x03)
        #expect(codigos[0].codigos.map(\.texto) == ["P0171", "P0300", "P0301", "P0420"])
    }

    @Test func can29Bits() throws {
        let coche = CocheSimulado(
            protocolo: .can29bits500k,
            centralitas: [CentralitaSimulada(direccion: "18DAF110", pids: [0x0D: [0x32]])]
        )
        var banco = Banco(coche)
        try banco.iniciar()
        #expect(banco.protocolo == .can29bits500k)
        let mensajes = try banco.mensajes(.datosActuales(pid: 0x0D))
        #expect(mensajes.first?.ecu == "18DAF110")
        let velocidad = try DecodificadorPID.velocidad(try banco.datosPID(0x0D))
        #expect(velocidad == 50)
    }

    @Test(arguments: [CocheSimulado.gasolinaConP0420, .dieselConFAP, .clasicoISO9141])
    func unEscaneoSoloEnviaComandosDeLaListaBlanca(coche: CocheSimulado) throws {
        var banco = Banco(coche)
        try banco.iniciar()
        _ = try banco.datosPID(0x01)
        _ = try banco.codigos(.codigosAlmacenados, servicio: 0x03)
        _ = try banco.codigos(.codigosPendientes, servicio: 0x07)
        _ = try banco.vin()
        #expect(banco.simulador.comandosRecibidos.allSatisfy { ListaBlanca.permite($0) })
    }
}
