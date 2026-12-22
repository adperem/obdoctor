import ObdTransporte
import SwiftUI

/// Pantalla principal "Mi coche": un acceso por cada momento del producto.
/// "Testigo encendido" ya conecta y lee el coche; ITV y compraventa llegan en sus hitos.
struct RaizView: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Momento.allCases) { momento in
                        NavigationLink(value: momento) {
                            Label(momento.titulo, systemImage: momento.icono)
                                .font(.headline)
                                .padding(.vertical, 8)
                        }
                    }
                }
                Section {
                    NavigationLink {
                        BuscadorCodigoView()
                    } label: {
                        Label("Buscar un código", systemImage: "magnifyingglass")
                    }
                } footer: {
                    Text("Si te han dado un código en el taller o lo has visto en otro lector.")
                }
                Section("Coche activo") {
                    Text("Todavía no has añadido ningún coche.")
                        .foregroundStyle(.secondary)
                }
                Section {
                    NavigationLink {
                        LicenciasView()
                    } label: {
                        Label("Licencias", systemImage: "doc.text")
                    }
                }
            }
            .navigationTitle("Mi coche")
            .navigationDestination(for: Momento.self) { momento in
                switch momento {
                case .testigo:
                    ConexionView()
                case .itv, .compraventa:
                    PendienteView(titulo: momento.titulo, mensaje: momento.pendiente)
                }
            }
        }
        .avisoFalloSesion()
    }
}

/// Los tres momentos de necesidad, en el orden de la pantalla principal.
enum Momento: String, CaseIterable, Identifiable, Hashable {
    case testigo
    case itv
    case compraventa

    var id: String { rawValue }

    var titulo: LocalizedStringKey {
        switch self {
        case .testigo: "Tengo un testigo encendido"
        case .itv: "Voy a pasar la ITV"
        case .compraventa: "Voy a comprar o vender un coche"
        }
    }

    var icono: String {
        switch self {
        case .testigo: "exclamationmark.triangle"
        case .itv: "checklist"
        case .compraventa: "car.2"
        }
    }

    var pendiente: LocalizedStringKey {
        switch self {
        case .testigo: "Aquí leerás los códigos de avería y sabrás si puedes seguir conduciendo."
        case .itv: "Aquí comprobarás lo que la ITV mira por OBD antes de ir."
        case .compraventa: "Aquí harás el informe del coche en 3 minutos, delante del vendedor."
        }
    }
}

private struct PendienteView: View {
    let titulo: LocalizedStringKey
    let mensaje: LocalizedStringKey

    var body: some View {
        ContentUnavailableView {
            Label(titulo, systemImage: "hammer")
        } description: {
            Text(mensaje)
        }
        .navigationTitle(titulo)
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    RaizView()
        .environment(SesionDiagnostico())
}
