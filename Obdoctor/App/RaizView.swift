import SwiftUI

/// Pantalla principal "Mi coche": un acceso por cada momento del producto.
/// En el Hito 1 los accesos son marcadores; cada hito rellena el suyo.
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
                Section("Coche activo") {
                    Text("Todavía no has añadido ningún coche.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Mi coche")
            .navigationDestination(for: Momento.self) { momento in
                PendienteView(titulo: momento.titulo, mensaje: momento.pendiente)
            }
        }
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
}
