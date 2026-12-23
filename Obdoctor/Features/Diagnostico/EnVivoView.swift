import ObdNucleo
import ObdTransporte
import SwiftUI

/// Datos en vivo con el coche parado. Si se mueve, la pantalla solo pide aparcar: no hay nada que mirar conduciendo.
struct EnVivoView: View {
    @Environment(SesionDiagnostico.self) private var sesion
    @Environment(\.scenePhase) private var faseEscena
    /// La lectura ha terminado sola, por un fallo. El aviso lo da la raíz de la app.
    @State private var parada = false
    @State private var reintentos = 0

    var body: some View {
        // Un contenedor fijo: con un Group, cada cambio de rama podría reiniciar la tarea de abajo.
        ZStack {
            if !sesion.estaConectada {
                ContentUnavailableView {
                    Label("Sin conexión", systemImage: "powerplug")
                } description: {
                    Text("Vuelve a conectar con el adaptador para ver los datos en vivo.")
                }
            } else if parada {
                ContentUnavailableView {
                    Label("No se han podido leer los datos", systemImage: "exclamationmark.triangle")
                } actions: {
                    Button("Volver a intentarlo") { reintentos += 1 }
                }
            } else if let lectura = sesion.lecturaEnVivo {
                if lectura.enMovimiento {
                    ContentUnavailableView {
                        Label("Aparca para ver los datos", systemImage: "parkingsign.circle")
                    } description: {
                        Text("El coche se está moviendo.")
                    }
                } else {
                    datos(lectura)
                }
            } else {
                ProgressView("Leyendo el coche…")
            }
        }
        .navigationTitle("Datos en vivo")
        .navigationBarTitleDisplayMode(.inline)
        // Con el iPhone bloqueado o la app detrás no se lee: gastaría batería para nadie.
        .task(id: Turno(activa: faseEscena == .active, reintento: reintentos)) {
            guard faseEscena == .active else { return }
            parada = false
            await sesion.seguirEnVivo()
            if !Task.isCancelled { parada = true }
        }
    }

    private func datos(_ lectura: LecturaEnVivo) -> some View {
        List {
            Section {
                if lectura.motor.estaVacia && lectura.tension == nil {
                    Text("Este coche no da datos en vivo.")
                        .foregroundStyle(.secondary)
                }
                FilasLecturaMotor(lectura: lectura.motor)
                    .accessibilityAddTraits(.updatesFrequently)
                if let tension = lectura.tension {
                    LabeledContent("Tensión de la batería") {
                        Text("\(tension, format: .number.precision(.fractionLength(1))) V")
                    }
                    .accessibilityAddTraits(.updatesFrequently)
                }
            } footer: {
                Text("Míralos con el coche aparcado. Si arrancas el motor, que sea al aire libre o con buena ventilación.")
            }
        }
        .monospacedDigit()
    }
}

/// Cuándo hay que empezar a leer de nuevo.
private struct Turno: Equatable {
    let activa: Bool
    let reintento: Int
}

#Preview {
    NavigationStack {
        EnVivoView()
    }
    .environment(SesionDiagnostico())
}
