import Foundation
import ObdNucleo
import ObdTransporte
import SimuladorELM
import Testing

@Suite("Sesión de diagnóstico")
@MainActor
struct SesionDiagnosticoTests {
    @Test func empiezaSinConexion() {
        let sesion = SesionDiagnostico()
        #expect(sesion.fase == .inactiva)
        #expect(sesion.tipo == nil)
        #expect(!sesion.estaConectada)
    }

    @Test func conectaConElCocheDeDemostracion() async {
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: CanalSimulado(coche: .gasolinaConP0420))
        #expect(sesion.fase == .conectada)
        #expect(sesion.tipo == .demo)
        #expect(sesion.informacion?.protocolo == .can11bits500k)
        #expect(sesion.fallo == nil)
    }

    @Test func escaneaYGuardaElResultado() async {
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: CanalSimulado(coche: .gasolinaConP0420))
        await sesion.escanear()
        #expect(sesion.fase == .conectada)
        #expect(sesion.resultado?.almacenados.first?.codigos.map(\.texto) == ["P0420"])
        #expect(sesion.resultado?.estado?.testigoEncendido == true)
    }

    @Test func alDesconectarSeConservaElResultado() async {
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: CanalSimulado(coche: .dieselConFAP))
        await sesion.escanear()
        await sesion.desconectar()
        #expect(sesion.fase == .inactiva)
        #expect(sesion.informacion == nil)
        #expect(sesion.resultado?.almacenados.first?.codigos.map(\.texto) == ["P2002"])
    }

    @Test func sinContactoVuelveAlPrincipioConElMotivo() async {
        var coche = CocheSimulado.gasolinaConP0420
        coche.contactoPuesto = false
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: CanalSimulado(coche: coche))
        #expect(sesion.fase == .inactiva)
        #expect(sesion.tipo == nil)
        #expect(sesion.fallo == .sinContacto)
    }

    @Test func laLecturaRecuerdaQueEraDeDemostracion() async {
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: CanalSimulado(coche: .gasolinaConP0420))
        #expect(sesion.tipoResultado == nil)
        await sesion.escanear()
        await sesion.desconectar()
        #expect(sesion.tipoResultado == .demo)
        #expect(sesion.fechaResultado != nil)
    }

    @Test func leerParaInformeNoDevuelveUnaLecturaAnterior() async {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: canal)
        #expect(await sesion.leerParaInforme()?.esDemostracion == true)
        await canal.programar(.respuesta("?\r\r>"), para: "03")
        await canal.programar(.respuesta("CAN ERROR\r\r>"), para: "03")
        await canal.programar(.respuesta("CAN ERROR\r\r>"), para: "03")
        await canal.programar(.respuesta("CAN ERROR\r\r>"), para: "03")
        let repetida = await sesion.leerParaInforme()
        #expect(repetida == nil)
        #expect(sesion.resultado != nil)
    }

    @Test func alConectarOtraVezLaLecturaDeUnInformeDejaDeValer() async throws {
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: CanalSimulado(coche: .gasolinaConP0420))
        let lectura = try #require(await sesion.leerParaInforme())
        await sesion.desconectar()
        #expect(sesion.sigueValiendo(lectura))
        await sesion.conectar(canal: CanalSimulado(coche: .dieselConFAP))
        #expect(!sesion.sigueValiendo(lectura))
    }

    @Test func mideLaBateria() async throws {
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: CanalSimulado(coche: CocheSimulado.gasolinaConP0420.conMotorParado()))
        let medida = try #require(await sesion.medirBateria(durante: .milliseconds(50), cada: .milliseconds(5)))
        #expect(medida.minima == 12.6)
        #expect(medida.maxima == 12.6)
        #expect(medida.revoluciones == 0)
        #expect(sesion.fase == .conectada)
        #expect(sesion.tensionMedida == 12.6)
    }

    @Test func alArrancarSeSaltanLosFallosPasajeros() async throws {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: canal)
        await canal.programar(.tiempoAgotado, para: "ATRV")
        await canal.programar(.respuesta("LV RESET\r\r>"), para: "ATRV")
        let medida = try #require(await sesion.medirBateria(durante: .milliseconds(100), cada: .milliseconds(5)))
        #expect(medida.minima == 12.6)
        #expect(sesion.fase == .conectada)
        #expect(sesion.fallo == nil)
    }

    @Test func perderElAdaptadorMidiendoCierraLaSesion() async {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: canal)
        await canal.programar(.desconexion, para: "ATRV")
        let medida = await sesion.medirBateria(durante: .milliseconds(50), cada: .milliseconds(5))
        #expect(medida == nil)
        #expect(sesion.fase == .inactiva)
        #expect(sesion.fallo == .desconectado)
    }

    @Test func escanearSinConexionNoHaceNada() async {
        let sesion = SesionDiagnostico()
        await sesion.escanear()
        #expect(sesion.fase == .inactiva)
        #expect(sesion.resultado == nil)
    }

    @Test func laDesconexionDuranteElEscaneoCierraLaSesion() async {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: canal)
        await canal.programar(.desconexion, para: "03")
        await sesion.escanear()
        #expect(sesion.fase == .inactiva)
        #expect(sesion.fallo == .desconectado)
        #expect(sesion.resultado == nil)
    }

    @Test func unErrorDelBusNoCierraLaSesion() async {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: canal)
        for _ in 0..<3 {
            await canal.programar(.respuesta("CAN ERROR\r\r>"), para: "03")
        }
        await sesion.escanear()
        #expect(sesion.fase == .conectada)
        #expect(sesion.fallo == .comunicacion)
        // Se puede volver a intentar.
        await sesion.escanear()
        #expect(sesion.fallo == nil)
        #expect(sesion.resultado != nil)
    }

    @Test func alVolverALeerSeOlvidaElNoPeroNoElSi() async {
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: CanalSimulado(coche: .gasolinaConP0420))
        await sesion.escanear()
        sesion.testigoParpadea = false
        await sesion.escanear()
        #expect(sesion.testigoParpadea == nil)
        sesion.testigoParpadea = true
        await sesion.escanear()
        #expect(sesion.testigoParpadea == true)
        // Otra conexión puede ser otro coche.
        await sesion.desconectar()
        await sesion.conectar(canal: CanalSimulado(coche: .dieselConFAP))
        #expect(sesion.testigoParpadea == nil)
    }

    // MARK: - Datos en vivo

    /// Empieza a leer en vivo y espera a la primera lectura (o a que la sesión salga de esa fase).
    private func empezarEnVivo(_ sesion: SesionDiagnostico) async -> Task<Void, Never> {
        let tarea = Task { await sesion.seguirEnVivo(cada: .milliseconds(1)) }
        for _ in 0..<2000 where sesion.lecturaEnVivo == nil {
            try? await Task.sleep(for: .milliseconds(1))
        }
        return tarea
    }

    @Test func leeEnVivoHastaQueSeCancela() async {
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: CanalSimulado(coche: .gasolinaConP0420))
        let tarea = await empezarEnVivo(sesion)
        #expect(sesion.lecturaEnVivo?.motor.revoluciones == 800)
        #expect(sesion.fase == .enVivo)
        #expect(sesion.estaConectada)
        // Mientras tanto no se puede escanear: habría dos conversaciones con el adaptador.
        await sesion.escanear()
        #expect(sesion.resultado == nil)

        tarea.cancel()
        await tarea.value
        // Salir de la pantalla no es un fallo ni cierra la sesión.
        #expect(sesion.fase == .conectada)
        #expect(sesion.fallo == nil)
        await sesion.escanear()
        #expect(sesion.resultado != nil)
    }

    @Test func alVolverALaPantallaSigueLeyendo() async {
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: CanalSimulado(coche: .gasolinaConP0420))
        let primera = await empezarEnVivo(sesion)
        primera.cancel()
        // Sin esperar a que termine la primera.
        let segunda = Task { await sesion.seguirEnVivo(cada: .milliseconds(1)) }
        await primera.value
        for _ in 0..<2000 where sesion.fase != .enVivo {
            try? await Task.sleep(for: .milliseconds(1))
        }
        #expect(sesion.fase == .enVivo)
        segunda.cancel()
        await segunda.value
        #expect(sesion.fase == .conectada)
    }

    @Test func desconectarCortaLaLecturaEnVivo() async {
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: CanalSimulado(coche: .gasolinaConP0420))
        let tarea = await empezarEnVivo(sesion)
        await sesion.desconectar()
        await tarea.value
        #expect(sesion.fase == .inactiva)
        #expect(sesion.lecturaEnVivo == nil)
        #expect(sesion.fallo == nil)
    }

    @Test func enVivoAguantaUnErrorSueltoDelBus() async {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: canal)
        // Tres respuestas malas agotan los reintentos de una lectura, no la sesión.
        for _ in 0..<3 {
            await canal.programar(.respuesta("CAN ERROR\r\r>"), para: "010C")
        }
        let tarea = await empezarEnVivo(sesion)
        #expect(sesion.lecturaEnVivo != nil)
        #expect(sesion.fallo == nil)
        tarea.cancel()
        await tarea.value
    }

    @Test func enVivoSeRindeSiElBusNoSeRecupera() async {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: canal)
        for _ in 0..<9 {
            await canal.programar(.respuesta("CAN ERROR\r\r>"), para: "010C")
        }
        await sesion.seguirEnVivo(cada: .milliseconds(1))
        #expect(sesion.fase == .conectada)
        #expect(sesion.fallo == .comunicacion)
    }

    @Test func siSePierdeElAdaptadorEnVivoSeCierraLaSesion() async {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: canal)
        await canal.programar(.desconexion, para: "0105")
        await sesion.seguirEnVivo(cada: .milliseconds(1))
        #expect(sesion.fase == .inactiva)
        #expect(sesion.fallo == .desconectado)
    }

    @Test func enVivoSinConexionNoHaceNada() async {
        let sesion = SesionDiagnostico()
        await sesion.seguirEnVivo()
        #expect(sesion.fase == .inactiva)
        #expect(sesion.fallo == nil)
    }

    // MARK: - Borrado

    /// Lo que hace la pantalla cuando el usuario acepta: confirma lo que está viendo.
    private func confirmacion(_ sesion: SesionDiagnostico, motorParado: Bool = false) -> ConfirmacionBorrado {
        ConfirmacionBorrado(
            momento: Date(),
            codigosMostrados: sesion.resultado?.codigosBorrables ?? [],
            paradoConfirmado: motorParado
        )
    }

    @Test func borraYVuelveALeer() async {
        let canal = CanalSimulado(coche: CocheSimulado.gasolinaConP0420.conMotorParado())
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: canal)
        await sesion.escanear()
        let borrado = await sesion.borrarCodigos(confirmacion(sesion))
        #expect(borrado)
        #expect(sesion.fase == .conectada)
        #expect(sesion.fallo == nil)
        #expect(sesion.resultado?.codigosBorrables.isEmpty == true)
        #expect(sesion.resultado?.estado?.testigoEncendido == false)
    }

    @Test func conElMotorEnMarchaNoBorraYSigueConectada() async {
        let canal = CanalSimulado(coche: .gasolinaConP0420)
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: canal)
        await sesion.escanear()
        let borrado = await sesion.borrarCodigos(confirmacion(sesion))
        #expect(!borrado)
        #expect(sesion.fase == .conectada)
        #expect(sesion.fallo == .motorEnMarcha)
        #expect(sesion.resultado?.codigosBorrables.map(\.texto) == ["P0420"])
        let recibidos = await canal.comandosRecibidos
        #expect(!recibidos.contains("04"))
    }

    @Test func sinRevolucionesPideQueLoDigaElUsuario() async {
        var coche = CocheSimulado.gasolinaConP0420
        coche.centralitas[0].pids[0x0C] = nil
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: CanalSimulado(coche: coche))
        await sesion.escanear()
        let sinDecirlo = await sesion.borrarCodigos(confirmacion(sesion))
        #expect(!sinDecirlo)
        #expect(sesion.fallo == .paradaSinComprobar)
        let diciendolo = await sesion.borrarCodigos(confirmacion(sesion, motorParado: true))
        #expect(diciendolo)
        #expect(sesion.fallo == nil)
    }

    @Test func siElCocheNoConfirmaSeConservaLaLectura() async {
        let canal = CanalSimulado(coche: CocheSimulado.gasolinaConP0420.conMotorParado())
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: canal)
        await sesion.escanear()
        await canal.programar(.respuesta("NO DATA\r\r>"), para: "04")
        let borrado = await sesion.borrarCodigos(confirmacion(sesion))
        #expect(!borrado)
        #expect(sesion.fase == .conectada)
        #expect(sesion.fallo == .borradoSinConfirmar)
        #expect(sesion.resultado != nil)
    }

    @Test func siFallaLaLecturaPosteriorNoQuedaLaAntigua() async {
        let canal = CanalSimulado(coche: CocheSimulado.gasolinaConP0420.conMotorParado())
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: canal)
        await sesion.escanear()
        await canal.programar(.desconexion, para: "03")
        let borrado = await sesion.borrarCodigos(confirmacion(sesion))
        #expect(borrado)
        #expect(sesion.fase == .inactiva)
        #expect(sesion.fallo == .desconectado)
        #expect(sesion.resultado == nil)
    }

    @Test func borrarSinConexionNoHaceNada() async {
        let sesion = SesionDiagnostico()
        let borrado = await sesion.borrarCodigos(confirmacion(sesion))
        #expect(!borrado)
        #expect(sesion.fase == .inactiva)
        #expect(sesion.fallo == nil)
    }

    @Test(arguments: ["8.8.8.8", "192.168.0", "adaptador.local", ""])
    func unaDireccionWiFiNoValidaNoSaleALaRed(ip: String) async {
        let sesion = SesionDiagnostico()
        await sesion.conectarWiFi(ip: ip, puerto: 35000)
        #expect(sesion.fallo == .direccionInvalida)
        #expect(sesion.fase == .inactiva)
        #expect(sesion.tipo == nil)
    }

    @Test func noSeConectaDosVeces() async {
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: CanalSimulado(coche: .gasolinaConP0420))
        await sesion.conectar(canal: CanalSimulado(coche: .clasicoISO9141))
        #expect(sesion.informacion?.protocolo == .can11bits500k)
    }

    @Test func enSegundoPlanoLaDemoSigueConectada() async {
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: CanalSimulado(coche: .gasolinaConP0420))
        await sesion.pasarASegundoPlano()
        #expect(sesion.fase == .conectada)
    }
}
