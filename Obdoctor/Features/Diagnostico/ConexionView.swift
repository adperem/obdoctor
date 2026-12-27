import ObdNucleo
import ObdTransporte
import SimuladorELM
import SwiftUI

/// "Tengo un testigo encendido": conectar con el adaptador (o con el coche de demostración), leer el
/// coche y ver el resultado.
struct ConexionView: View {
    @Environment(SesionDiagnostico.self) private var sesion
    @State private var mostrarBorrado = false
    @State private var mostrarEnVivo = false

    var body: some View {
        List {
            SeccionesConexion()
            if sesion.estaConectada {
                seccionAcciones
            }
            if let resultado = sesion.resultado {
                SeccionVeredicto(resultado: resultado)
                ResumenEscaneoSection(resultado: resultado)
                SeccionGuardarEnGaraje(resultado: resultado)
            }
        }
        .navigationTitle("Testigo encendido")
        .navigationBarTitleDisplayMode(.inline)
        // Fuera de la lista: los botones desaparecen mientras se habla con el coche y la pantalla tiene que seguir abierta.
        .navigationDestination(isPresented: $mostrarBorrado) {
            BorradoView()
        }
        .navigationDestination(isPresented: $mostrarEnVivo) {
            EnVivoView()
        }
    }

    private var seccionAcciones: some View {
        Section {
            if sesion.estaHablandoConElCoche {
                FilaEnCurso(texto: sesion.fase == .borrando ? "Borrando los códigos…" : "Leyendo el coche…")
            } else {
                Button {
                    Task { await sesion.escanear() }
                } label: {
                    Label(sesion.resultado == nil ? "Leer el coche" : "Volver a leer", systemImage: "magnifyingglass")
                        .font(.headline)
                }
                Button {
                    mostrarEnVivo = true
                } label: {
                    Label("Ver datos en vivo", systemImage: "gauge.with.needle")
                }
                if let resultado = sesion.resultado, !resultado.codigosBorrables.isEmpty {
                    Button {
                        mostrarBorrado = true
                    } label: {
                        Label("Borrar códigos", systemImage: "eraser")
                    }
                }
            }
        }
    }
}

/// Coches simulados que se pueden elegir sin adaptador. Todos con el contacto puesto y el motor parado,
/// para que se pueda recorrer también el borrado de códigos.
enum CocheDemostracion: String, CaseIterable, Identifiable {
    case gasolina
    case diesel
    case antiguo

    var id: String { rawValue }

    var nombre: LocalizedStringKey {
        switch self {
        case .gasolina: "Gasolina con el testigo encendido"
        case .diesel: "Diésel con el filtro de partículas"
        case .antiguo: "Gasolina de 2005"
        }
    }

    var coche: CocheSimulado {
        let enMarcha: CocheSimulado = switch self {
        case .gasolina: .gasolinaConP0420
        case .diesel: .dieselConFAP
        case .antiguo: .clasicoISO9141
        }
        return enMarcha.conMotorParado()
    }
}

#Preview {
    NavigationStack {
        ConexionView()
    }
    .environment(SesionDiagnostico())
}
