import Conocimiento
import Foundation
import ObdNucleo
import ObdTransporte
import SimuladorELM
import Testing
@testable import Obdoctor

@Suite("App")
@MainActor
struct ObdoctorTests {
    @Test func laPantallaPrincipalTieneLosTresMomentos() {
        #expect(Momento.allCases == [.testigo, .itv, .compraventa])
    }

    @Test func noHayExcepcionesDeATS() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "NSAppTransportSecurity") == nil)
    }

    @Test func noSeExponenDocumentosEnArchivos() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "UIFileSharingEnabled") as? Bool == false)
        #expect(Bundle.main.object(forInfoDictionaryKey: "LSSupportsOpeningDocumentsInPlace") as? Bool == false)
    }

    @Test func explicaElUsoDeBluetoothYDeLaRedLocal() {
        let bluetooth = Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") as? String
        let redLocal = Bundle.main.object(forInfoDictionaryKey: "NSLocalNetworkUsageDescription") as? String
        #expect(bluetooth?.contains("adaptador") == true)
        #expect(redLocal?.contains("adaptador") == true)
    }

    @Test func soloElModoDeFondoDeBluetooth() {
        let modos = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
        #expect(modos == ["bluetooth-central"])
    }

    @Test func losCochesDeDemostracionSonDistintos() {
        let vins = Set(CocheDemostracion.allCases.compactMap { $0.coche.centralitas.first?.vin })
        #expect(vins.count == CocheDemostracion.allCases.count)
    }

    /// El modo demo tiene que poder recorrer la app entera, también el borrado, que exige el motor parado.
    @Test(arguments: CocheDemostracion.allCases)
    func seBorranLosCodigosDeCadaCocheDeDemostracion(coche: CocheDemostracion) async {
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: CanalSimulado(coche: coche.coche))
        await sesion.escanear()
        let codigos = sesion.resultado?.codigosBorrables ?? []
        #expect(!codigos.isEmpty)
        let borrado = await sesion.borrarCodigos(ConfirmacionBorrado(momento: Date(), codigosMostrados: codigos))
        #expect(borrado)
        #expect(sesion.resultado?.codigosBorrables.isEmpty == true)
    }

    /// La demostración enseña el veredicto, no un "no lo sabemos".
    @Test(arguments: CocheDemostracion.allCases)
    func cadaCocheDeDemostracionTieneVeredicto(coche: CocheDemostracion) async throws {
        let sesion = SesionDiagnostico()
        await sesion.conectar(canal: CanalSimulado(coche: coche.coche))
        await sesion.escanear()
        let resultado = try #require(sesion.resultado)
        let general = try BaseConocimiento.cargar().veredictoGeneral(de: resultado)
        #expect(general.veredicto != nil)
        #expect(general.codigosSinValorar.isEmpty)
    }

    @Test func noHayServiciosBonjour() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "NSBonjourServices") == nil)
    }
}
