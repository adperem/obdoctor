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
