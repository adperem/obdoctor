import Foundation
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

    @Test func noHayServiciosBonjour() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "NSBonjourServices") == nil)
    }
}
