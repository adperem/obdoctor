import Conocimiento
import Garaje
import ObdTransporte
import SwiftUI

@main
struct ObdoctorApp: App {
    @State private var sesion = SesionDiagnostico()
    @State private var garaje = GarajeModelo()
    @State private var tienda = Tienda()
    @State private var conocimiento: BaseConocimiento?
    @AppStorage(Avisos.claveActivados) private var avisos = false
    @Environment(\.scenePhase) private var faseEscena

    /// Lo que, al cambiar, obliga a programar las notificaciones otra vez.
    private struct ProgramaAvisos: Equatable {
        let garaje: Garaje
        let pro: Bool
        let activados: Bool
    }

    var body: some Scene {
        WindowGroup {
            RaizView()
                .environment(sesion)
                .environment(garaje)
                .environment(tienda)
                .environment(\.conocimiento, conocimiento)
                .task {
                    // Unas décimas de segundo leyendo JSON: fuera del hilo principal.
                    conocimiento = await Task.detached(priority: .userInitiated) {
                        try? BaseConocimiento.cargar()
                    }.value
                }
                .task {
                    await tienda.arrancar()
                }
                .task(id: ProgramaAvisos(garaje: garaje.garaje, pro: tienda.esPro, activados: avisos)) {
                    await Avisos.reprogramar(garaje: garaje.garaje, pro: tienda.esPro)
                }
        }
        .onChange(of: faseEscena) { _, fase in
            switch fase {
            case .active:
                // Si la app arrancó con el iPhone bloqueado, ahora ya puede leer el archivo.
                garaje.cargar()
            case .background:
                // Por Wi-Fi el socket no sobrevive a la suspensión: se cierra al salir.
                Task { await sesion.pasarASegundoPlano() }
            default:
                break
            }
        }
    }
}
