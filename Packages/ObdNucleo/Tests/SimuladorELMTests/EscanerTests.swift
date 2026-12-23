import Foundation
import ObdNucleo
import SimuladorELM
import Synchronization
import Testing

@Suite("Escáner sobre el canal simulado")
struct EscanerTests {
    static let ahora = Date(timeIntervalSince1970: 1_800_000_000)

    private func crearEscaner(_ canal: CanalSimulado) -> Escaner {
        Escaner(canal: canal, reloj: { EscanerTests.ahora })
    }

    // MARK: - Conexión

    @Test func conectaYDetectaElProtocolo() async throws {
        let escaner = crearEscaner(CanalSimulado(coche: .gasolinaConP0420))
        let informacion = try await escaner.conectar()
        #expect(informacion.version == "ELM327 v1.5")
        #expect(informacion.protocolo == .can11bits500k)
        #expect(informacion.tensionBateria == 12.6)
    }

    @Test func sinContacto() async {
        var coche = CocheSimulado.gasolinaConP0420
        coche.contactoPuesto = false
        let escaner = crearEscaner(CanalSimulado(coche: coche))
        await #expect(throws: ErrorEscaner.sinContacto) {
            try await escaner.conectar()
        }
    }

    @Test func adaptadorQueNoResponde() async {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        await canal.programar(.tiempoAgotado, para: "ATZ")
        let escaner = crearEscaner(canal)
        await #expect(throws: ErrorEscaner.adaptadorNoResponde) {
            try await escaner.conectar()
        }
    }

    @Test func clonQueNoEntiendeLasCabeceras() async {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        await canal.programar(.respuesta("?\r\r>"), para: "ATH1")
        let escaner = crearEscaner(canal)
        await #expect(throws: ErrorEscaner.adaptadorNoCompatible) {
            try await escaner.conectar()
        }
    }

    @Test func clonQueNoEntiendeLosEspaciosSigueSirviendo() async throws {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        await canal.programar(.respuesta("?\r\r>"), para: "ATS0")
        await canal.programar(.respuesta("?\r\r>"), para: "ATL0")
        let escaner = crearEscaner(canal)
        let informacion = try await escaner.conectar()
        #expect(informacion.protocolo == .can11bits500k)
    }

    @Test func escanearSinConectar() async {
        let escaner = crearEscaner(CanalSimulado(coche: .gasolinaConP0420))
        await #expect(throws: ErrorEscaner.sinConectar) {
            try await escaner.escanear()
        }
    }

    @Test func cancelado() async {
        let escaner = crearEscaner(CanalSimulado(coche: .gasolinaConP0420))
        let fallo = await Task { () async -> ErrorEscaner? in
            withUnsafeCurrentTask { $0?.cancel() }
            do throws(ErrorEscaner) {
                _ = try await escaner.conectar()
                return nil
            } catch {
                return error
            }
        }.value
        #expect(fallo == .cancelado)
    }

    // MARK: - Escaneo

    @Test func gasolinaConTestigo() async throws {
        let escaner = crearEscaner(CanalSimulado(coche: .gasolinaConP0420))
        _ = try await escaner.conectar()
        let resultado = try await escaner.escanear()

        #expect(resultado.estado?.testigoEncendido == true)
        #expect(resultado.estado?.numeroCodigos == 1)
        #expect(resultado.almacenados.map(\.ecu) == ["7E8", "7E9"])
        #expect(resultado.almacenados[0].codigos.map(\.texto) == ["P0420"])
        #expect(resultado.pendientes.allSatisfy { $0.codigos.isEmpty })
        #expect(resultado.permanentes?.first?.codigos.map(\.texto) == ["P0420"])
        #expect(resultado.vin?.valor == "VSSZZZ5FZDEM00001")
        #expect(resultado.kilometrosDesdeBorrado == 4660)
        #expect(resultado.minutosDesdeBorrado == 4660)
        #expect(resultado.kilometrosConTestigo == 42)
        #expect(resultado.minutosConTestigo == 60)
        #expect(resultado.tensionModulo == 14.22)
        #expect(resultado.odometro == nil)
        #expect(resultado.pidsAdmitidos.isSuperset(of: [0x01, 0x0C, 0x31, 0x4E]))
    }

    @Test func dieselConFAP() async throws {
        let escaner = crearEscaner(CanalSimulado(coche: .dieselConFAP))
        _ = try await escaner.conectar()
        let resultado = try await escaner.escanear()
        #expect(resultado.estado?.encendido == .compresion)
        #expect(resultado.estado?.pendientes == [.filtroParticulas])
        #expect(resultado.almacenados[0].codigos.map(\.texto) == ["P2002"])
        #expect(resultado.pendientes[0].codigos.map(\.texto) == ["P2463"])
        #expect(resultado.vin?.valor == "VF1RFB00DEM000002")
    }

    @Test func clasicoSinCodigosPermanentes() async throws {
        let escaner = crearEscaner(CanalSimulado(coche: .clasicoISO9141))
        let informacion = try await escaner.conectar()
        #expect(informacion.protocolo == .iso9141)
        let resultado = try await escaner.escanear()
        #expect(resultado.almacenados[0].codigos.map(\.texto) == ["P0171"])
        #expect(resultado.permanentes == nil)
        #expect(resultado.kilometrosDesdeBorrado == nil)
        #expect(resultado.kilometrosConTestigo == 100)
        #expect(resultado.vin?.valor == "VF7DEM00000000003")
    }

    @Test func reintentaTrasUnBufferLleno() async throws {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        await canal.programar(.respuesta("BUFFER FULL\r\r>"), para: "03")
        let resultado = try await escaner.escanear()
        #expect(resultado.almacenados[0].codigos.map(\.texto) == ["P0420"])
    }

    @Test func seRindeSiElBusSigueFallando() async throws {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        for _ in 0..<3 {
            await canal.programar(.respuesta("CAN ERROR\r\r>"), para: "03")
        }
        await #expect(throws: ErrorEscaner.comunicacion) {
            try await escaner.escanear()
        }
    }

    @Test func respuestaNegativaDeUnaCentralitaNoAbortaElEscaneo() async throws {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        // El cambio contesta "servicio no admitido" (7F 0A 11) a los permanentes.
        await canal.programar(.respuesta("7E8 04 4A 01 04 20\r7E9 03 7F 0A 11\r\r>"), para: "0A")
        let resultado = try await escaner.escanear()
        #expect(resultado.permanentes?.map(\.ecu) == ["7E8"])
    }

    @Test func soloRespuestasNegativasEsComoNoData() async throws {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        await canal.programar(.respuesta("7E8 03 7F 0A 11\r\r>"), para: "0A")
        let resultado = try await escaner.escanear()
        #expect(resultado.permanentes == nil)
    }

    // MARK: - Datos congelados

    @Test func leeLosDatosDeCuandoFallo() async throws {
        let escaner = crearEscaner(CanalSimulado(coche: .gasolinaConP0420))
        _ = try await escaner.conectar()
        let resultado = try await escaner.escanear()
        let congelados = try #require(resultado.congelados)
        #expect(congelados.ecu == "7E8")
        #expect(congelados.codigo.texto == "P0420")
        #expect(congelados.lectura.carga.map { Int($0.rounded()) } == 45)
        #expect(congelados.lectura.temperatura == 86)
        #expect(congelados.lectura.revoluciones == 2000)
        #expect(congelados.lectura.velocidad == 70)
    }

    @Test(arguments: [CocheSimulado.dieselConFAP, .clasicoISO9141])
    func sinDatosCongelados(coche: CocheSimulado) async throws {
        let escaner = crearEscaner(CanalSimulado(coche: coche))
        _ = try await escaner.conectar()
        let resultado = try await escaner.escanear()
        #expect(resultado.congelados == nil)
    }

    /// El PID 02 a cero dice que no hay trama guardada, aunque conteste.
    @Test func conElCodigoACeroNoHayDatosCongelados() async throws {
        var coche = CocheSimulado.gasolinaConP0420
        coche.centralitas[0].congelados[0x02] = [0x00, 0x00]
        let canal = CanalSimulado(coche: coche)
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        let resultado = try await escaner.escanear()
        #expect(resultado.congelados == nil)
        let recibidos = await canal.comandosRecibidos
        #expect(recibidos.filter { $0.hasPrefix("02") } == ["020200"])
    }

    @Test func noMezclaLosDatosDeDosCentralitas() async throws {
        var coche = CocheSimulado.gasolinaConP0420
        coche.centralitas[0].congelados[0x0D] = nil
        coche.centralitas[1].congelados = [0x02: [0x07, 0x00], 0x0D: [0x14]]
        let escaner = crearEscaner(CanalSimulado(coche: coche))
        _ = try await escaner.conectar()
        let resultado = try await escaner.escanear()
        let congelados = try #require(resultado.congelados)
        #expect(congelados.codigo.texto == "P0420")
        #expect(congelados.lectura.velocidad == nil)
    }

    /// Un clon que no entiende la petición: el resto del escaneo tiene que salir igual.
    @Test func siElAdaptadorNoLosEntiendeElEscaneoSigue() async throws {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        await canal.programar(.respuesta("?\r\r>"), para: "020200")
        let resultado = try await escaner.escanear()
        #expect(resultado.congelados == nil)
        #expect(resultado.almacenados[0].codigos.map(\.texto) == ["P0420"])
        #expect(resultado.vin != nil)
    }

    @Test func desconexionAlLeerLosDatosCongelados() async throws {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        await canal.programar(.desconexion, para: "020C00")
        await #expect(throws: ErrorEscaner.desconectado) {
            try await escaner.escanear()
        }
    }

    @Test func desconexionDuranteElEscaneo() async throws {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        await canal.programar(.desconexion, para: "0902")
        await #expect(throws: ErrorEscaner.desconectado) {
            try await escaner.escanear()
        }
    }

    @Test func unEscaneoSoloEnviaComandosDeLaListaBlanca() async throws {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        _ = try await escaner.escanear()
        let recibidos = await canal.comandosRecibidos
        #expect(!recibidos.isEmpty)
        #expect(recibidos.allSatisfy { ListaBlanca.permite($0) })
    }

    // MARK: - Datos en vivo

    @Test func leeEnVivoSinEscanearAntes() async throws {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        let lectura = try await escaner.leerEnVivo()
        #expect(lectura.motor.velocidad == 0)
        #expect(lectura.motor.revoluciones == 800)
        #expect(lectura.motor.temperatura == 83)
        #expect(lectura.motor.carga == 20)
        #expect(lectura.tension == 14.22)
        #expect(!lectura.enMovimiento)
        let recibidos = await canal.comandosRecibidos
        #expect(recibidos.allSatisfy { ListaBlanca.permite($0) })
    }

    /// Los PID admitidos no cambian durante la conexión: preguntarlos cada vez haría la lectura más lenta.
    @Test func soloPreguntaUnaVezLosPIDAdmitidos() async throws {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        _ = try await escaner.leerEnVivo()
        let antes = await canal.comandosRecibidos.filter { $0 == "0120" }.count
        _ = try await escaner.leerEnVivo()
        let despues = await canal.comandosRecibidos.filter { $0 == "0120" }.count
        #expect(antes == 1)
        #expect(despues == 1)
    }

    /// Basta con que una centralita diga que se mueve.
    @Test func enMovimientoSoloLeeLaVelocidad() async throws {
        var coche = CocheSimulado.gasolinaConP0420
        coche.centralitas[1].pids[0x0D] = [0x32]
        let canal = CanalSimulado(coche: coche)
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        let lectura = try await escaner.leerEnVivo()
        #expect(lectura.enMovimiento)
        #expect(lectura.motor == LecturaMotor(velocidad: 50))
        #expect(lectura.tension == nil)
        let recibidos = await canal.comandosRecibidos
        #expect(recibidos.last == "010D")
    }

    @Test func siLaCentralitaNoDaLaTensionLaDaElAdaptador() async throws {
        let escaner = crearEscaner(CanalSimulado(coche: .clasicoISO9141))
        _ = try await escaner.conectar()
        let lectura = try await escaner.leerEnVivo()
        #expect(lectura.tension == 12.1)
        #expect(lectura.motor.carga == nil)
    }

    @Test func leerEnVivoSinConectar() async {
        let escaner = crearEscaner(CanalSimulado(coche: .gasolinaConP0420))
        await #expect(throws: ErrorEscaner.sinConectar) {
            try await escaner.leerEnVivo()
        }
    }

    // MARK: - Borrado

    @Test func borrarConConfirmacionYVolverAEscanear() async throws {
        let canal = CanalSimulado(coche: CocheSimulado.gasolinaConP0420.conMotorParado())
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        let antes = try await escaner.escanear()
        let confirmacion = ConfirmacionBorrado(
            momento: EscanerTests.ahora.addingTimeInterval(-5),
            codigosMostrados: antes.codigosBorrables
        )
        try await escaner.borrarCodigos(confirmacion)

        let despues = try await escaner.escanear()
        #expect(despues.almacenados.allSatisfy { $0.codigos.isEmpty })
        #expect(despues.codigosBorrables.isEmpty)
        #expect(despues.estado?.testigoEncendido == false)
        #expect(despues.kilometrosDesdeBorrado == 0)
        #expect(despues.estado?.pendientes.isEmpty == false)
        #expect(despues.permanentes?.first?.codigos.map(\.texto) == ["P0420"])
        let recibidos = await canal.comandosRecibidos
        #expect(recibidos.filter { $0 == "04" }.count == 1)
    }

    @Test func borrarConConfirmacionCaducadaNoLlegaAlCoche() async throws {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        let confirmacion = ConfirmacionBorrado(
            momento: EscanerTests.ahora.addingTimeInterval(-120),
            codigosMostrados: [try #require(CodigoAveria(texto: "P0420"))]
        )
        await #expect(throws: ErrorEscaner.listaBlanca(.confirmacionCaducada)) {
            try await escaner.borrarCodigos(confirmacion)
        }
        let recibidos = await canal.comandosRecibidos
        #expect(!recibidos.contains("04"))
    }

    /// Aunque el usuario diga que está parado, manda lo que diga el coche.
    @Test(arguments: [false, true])
    func conElMotorEnMarchaNoSeBorra(dichoPorElUsuario: Bool) async throws {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        let confirmacion = ConfirmacionBorrado(
            momento: EscanerTests.ahora,
            codigosMostrados: [try #require(CodigoAveria(texto: "P0420"))],
            paradoConfirmado: dichoPorElUsuario
        )
        await #expect(throws: ErrorEscaner.motorEnMarcha) {
            try await escaner.borrarCodigos(confirmacion)
        }
        let recibidos = await canal.comandosRecibidos
        #expect(recibidos.last == "010C")
        #expect(!recibidos.contains("04"))
    }

    @Test func bastaUnaCentralitaConRevolucionesParaNoBorrar() async throws {
        var coche = CocheSimulado.gasolinaConP0420.conMotorParado()
        coche.centralitas[1].pids[0x0C] = [0x0C, 0x80]
        let canal = CanalSimulado(coche: coche)
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        let confirmacion = ConfirmacionBorrado(
            momento: EscanerTests.ahora,
            codigosMostrados: [try #require(CodigoAveria(texto: "P0420"))]
        )
        await #expect(throws: ErrorEscaner.motorEnMarcha) {
            try await escaner.borrarCodigos(confirmacion)
        }
        let recibidos = await canal.comandosRecibidos
        #expect(!recibidos.contains("04"))
    }

    /// Un híbrido en eléctrico: 0 rpm y el coche en marcha.
    @Test(arguments: [false, true])
    func enMovimientoNoSeBorra(dichoPorElUsuario: Bool) async throws {
        var coche = CocheSimulado.gasolinaConP0420.conMotorParado()
        coche.centralitas[0].pids[0x0D] = [0x1E]
        let canal = CanalSimulado(coche: coche)
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        let confirmacion = ConfirmacionBorrado(
            momento: EscanerTests.ahora,
            codigosMostrados: [try #require(CodigoAveria(texto: "P0420"))],
            paradoConfirmado: dichoPorElUsuario
        )
        await #expect(throws: ErrorEscaner.cocheEnMovimiento) {
            try await escaner.borrarCodigos(confirmacion)
        }
        let recibidos = await canal.comandosRecibidos
        #expect(!recibidos.contains("04"))
    }

    /// Sin revoluciones (0C) o sin velocidad (0D).
    @Test(arguments: [UInt8(0x0C), 0x0D])
    func siFaltaUnDatoSoloSeBorraSiElUsuarioDiceQueEstaParado(pid: UInt8) async throws {
        var coche = CocheSimulado.gasolinaConP0420.conMotorParado()
        for indice in coche.centralitas.indices {
            coche.centralitas[indice].pids[pid] = nil
        }
        let canal = CanalSimulado(coche: coche)
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        let codigo = try #require(CodigoAveria(texto: "P0420"))

        await #expect(throws: ErrorEscaner.paradaSinComprobar) {
            try await escaner.borrarCodigos(ConfirmacionBorrado(momento: EscanerTests.ahora, codigosMostrados: [codigo]))
        }
        var recibidos = await canal.comandosRecibidos
        #expect(!recibidos.contains("04"))

        try await escaner.borrarCodigos(
            ConfirmacionBorrado(momento: EscanerTests.ahora, codigosMostrados: [codigo], paradoConfirmado: true)
        )
        recibidos = await canal.comandosRecibidos
        #expect(recibidos.filter { $0 == "04" }.count == 1)
    }

    /// Leer las revoluciones puede tardar: la confirmación se vuelve a comprobar al enviar el borrado.
    @Test func laConfirmacionQueCaducaMientrasSeCompruebaElMotorNoSale() async throws {
        let canal = CanalSimulado(coche: CocheSimulado.gasolinaConP0420.conMotorParado())
        // Cada consulta avanza 40 s: vale al empezar (0 s) y ha caducado al enviar el 04 (120 s).
        let reloj = RelojQueAvanza(desde: EscanerTests.ahora, paso: 40)
        let escaner = Escaner(canal: canal, reloj: { reloj.consultar() })
        _ = try await escaner.conectar()
        let confirmacion = ConfirmacionBorrado(
            momento: reloj.actual,
            codigosMostrados: [try #require(CodigoAveria(texto: "P0420"))]
        )
        await #expect(throws: ErrorEscaner.listaBlanca(.confirmacionCaducada)) {
            try await escaner.borrarCodigos(confirmacion)
        }
        let recibidos = await canal.comandosRecibidos
        #expect(recibidos.last == "010D")
        #expect(!recibidos.contains("04"))
    }

    @Test func codigosBorrablesSinRepetirNiPermanentes() async throws {
        var coche = CocheSimulado.dieselConFAP
        let repetido = try #require(CodigoAveria(texto: "P2002"))
        coche.centralitas[0].codigosPendientes.append(repetido)
        coche.centralitas[0].codigosPermanentes = [try #require(CodigoAveria(texto: "P0420"))]
        let escaner = crearEscaner(CanalSimulado(coche: coche))
        _ = try await escaner.conectar()
        let resultado = try await escaner.escanear()
        #expect(resultado.codigosBorrables.map(\.texto) == ["P2002", "P2463"])
        #expect(resultado.codigosPresentes.map(\.texto) == ["P0420", "P2002", "P2463"])
    }

    @Test func borrarSinRespuestaDelCoche() async throws {
        let canal = CanalSimulado(coche: CocheSimulado.gasolinaConP0420.conMotorParado())
        let escaner = crearEscaner(canal)
        _ = try await escaner.conectar()
        await canal.programar(.respuesta("NO DATA\r\r>"), para: "04")
        let confirmacion = ConfirmacionBorrado(
            momento: EscanerTests.ahora,
            codigosMostrados: [try #require(CodigoAveria(texto: "P0420"))]
        )
        await #expect(throws: ErrorEscaner.borradoSinRespuesta) {
            try await escaner.borrarCodigos(confirmacion)
        }
    }
}

/// Reloj de prueba que avanza un paso cada vez que se consulta.
private final class RelojQueAvanza: Sendable {
    private let hora: Mutex<Date>
    private let paso: TimeInterval

    init(desde inicio: Date, paso: TimeInterval) {
        hora = Mutex(inicio)
        self.paso = paso
    }

    var actual: Date { hora.withLock { $0 } }

    func consultar() -> Date {
        hora.withLock { valor in
            defer { valor = valor.addingTimeInterval(paso) }
            return valor
        }
    }
}
