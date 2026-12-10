import Conocimiento
import ObdTransporte
import SwiftUI

@main
struct ObdoctorApp: App {
    @State private var sesion = SesionDiagnostico()
    @State private var conocimiento: BaseConocimiento?
    @Environment(\.scenePhase) private var faseEscena

    var body: some Scene {
        WindowGroup {
            RaizView()
                .environment(sesion)
                .environment(\.conocimiento, conocimiento)
                .task {
                    // Unas décimas de segundo leyendo JSON: fuera del hilo principal.
                    conocimiento = await Task.detached(priority: .userInitiated) {
                        try? BaseConocimiento.cargar()
                    }.value
                }
        }
        .onChange(of: faseEscena) { _, fase in
            // Por Wi-Fi el socket no sobrevive a la suspensión: se cierra al salir.
            if fase == .background {
                Task { await sesion.pasarASegundoPlano() }
            }
        }
    }
}
