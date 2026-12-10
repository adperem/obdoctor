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

    @Test func noHayServiciosBonjour() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "NSBonjourServices") == nil)
    }
}
