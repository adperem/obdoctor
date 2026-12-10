import ObdTransporte
import SwiftUI

@main
struct ObdoctorApp: App {
    @State private var sesion = SesionDiagnostico()
    @Environment(\.scenePhase) private var faseEscena

    var body: some Scene {
        WindowGroup {
            RaizView()
                .environment(sesion)
        }
        .onChange(of: faseEscena) { _, fase in
            // Por Wi-Fi el socket no sobrevive a la suspensión: se cierra al salir.
            if fase == .background {
                Task { await sesion.pasarASegundoPlano() }
            }
        }
    }
}
