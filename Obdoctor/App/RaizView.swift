import ObdTransporte
import SwiftUI

/// Pantalla principal "Mi coche": el coche activo y un acceso por cada momento del producto.
struct RaizView: View {
    @Environment(GarajeModelo.self) private var modelo
    @State private var anadiendo = false

    var body: some View {
        NavigationStack {
            List {
                seccionCoche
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
                    SoloPro(titulo: "Probar la batería con Pro") {
                        NavigationLink {
                            BateriaView()
                        } label: {
                            Label("Probar la batería", systemImage: "minus.plus.batteryblock")
                        }
                    }
                } footer: {
                    Text("El buscador sirve si te han dado un código en el taller o lo has visto en otro lector.")
                }
            }
            .navigationTitle("Mi coche")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        AjustesView()
                    } label: {
                        Label("Ajustes", systemImage: "gearshape")
                    }
                }
            }
            .navigationDestination(for: Momento.self) { momento in
                switch momento {
                case .testigo: ConexionView()
                case .itv: PreITVView()
                case .compraventa: CompraventaView()
                }
            }
            .sheet(isPresented: $anadiendo) {
                CocheEditorView(coche: nil)
            }
        }
        .avisoFalloSesion()
        .avisoGaraje()
    }

    @ViewBuilder
    private var seccionCoche: some View {
        if let coche = modelo.garaje.activo {
            Section {
                NavigationLink {
                    CocheView(id: coche.id)
                } label: {
                    FilaCoche(coche: coche)
                }
                if let ultima = coche.escaneos.first {
                    NavigationLink {
                        EscaneoGuardadoView(coche: coche, escaneo: ultima)
                    } label: {
                        LabeledContent("Última lectura") {
                            Text(verbatim: ultima.fecha.formatted(date: .abbreviated, time: .omitted))
                        }
                    }
                }
                NavigationLink("Todos mis coches") {
                    GarajeView()
                }
            }
        } else {
            Section {
                Button("Añadir mi coche", systemImage: "plus") { anadiendo = true }
                NavigationLink {
                    FichaView(codigo: "P0420")
                } label: {
                    Label("Ver un ejemplo", systemImage: "eye")
                }
            } footer: {
                Text("Con tu coche guardado tienes la fecha de la ITV y el historial de lecturas.")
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
}

#Preview {
    RaizView()
        .environment(SesionDiagnostico())
        .environment(GarajeModelo())
        .environment(Tienda())
}
