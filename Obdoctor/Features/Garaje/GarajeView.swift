import Conocimiento
import Garaje
import SwiftUI

/// Todos los coches. Con el plan gratis, uno.
struct GarajeView: View {
    @Environment(GarajeModelo.self) private var modelo
    @Environment(Tienda.self) private var tienda
    @State private var anadiendo = false

    private var limite: Int { tienda.esPro ? Garaje.cochesPro : Garaje.cochesGratis }

    var body: some View {
        List {
            Section {
                ForEach(modelo.garaje.coches) { coche in
                    NavigationLink {
                        CocheView(id: coche.id)
                    } label: {
                        FilaCoche(coche: coche, activo: coche.id == modelo.garaje.activo?.id)
                    }
                }
            }
            Section {
                if modelo.garaje.coches.count < limite {
                    Button("Añadir un coche", systemImage: "plus") { anadiendo = true }
                } else if !tienda.esPro {
                    NavigationLink {
                        ProView()
                    } label: {
                        Label("Añadir más coches con Pro", systemImage: "lock")
                    }
                }
            }
        }
        .navigationTitle("Mis coches")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $anadiendo) {
            CocheEditorView(coche: nil)
        }
    }
}

struct FilaCoche: View {
    let coche: Coche
    var activo = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(verbatim: coche.nombre).font(.headline)
                if activo {
                    Text("Activo")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            TextoITV(coche: coche)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Cuándo toca la ITV de un coche, diciendo si es una estimación.
struct TextoITV: View {
    let coche: Coche

    var body: some View {
        if let itv = coche.proximaITV(hoy: Date()) {
            let dia = itv.fecha.formatted(date: .abbreviated, time: .omitted)
            if itv.estimada {
                Text("ITV hacia el \(dia), según la antigüedad")
            } else if itv.fecha < Calendar.current.startOfDay(for: Date()) {
                Label("ITV caducada el \(dia)", systemImage: "exclamationmark.triangle.fill")
            } else {
                Text("ITV hasta el \(dia)")
            }
        } else {
            Text("Añade la fecha de la ITV")
        }
    }
}

extension CategoriaVehiculo {
    var nombre: LocalizedStringKey {
        switch self {
        case .turismo: "Turismo"
        case .furgoneta: "Furgoneta"
        case .motocicleta: "Moto"
        }
    }
}

extension Combustible {
    var nombre: LocalizedStringKey {
        switch self {
        case .gasolina: "Gasolina"
        case .diesel: "Diésel"
        case .hibrido: "Híbrido"
        case .gas: "GLP o GNC"
        case .electrico: "Eléctrico"
        }
    }
}

extension View {
    /// Los errores al guardar el garaje, una sola vez y desde la raíz.
    func avisoGaraje() -> some View {
        modifier(AvisoGaraje())
    }
}

private struct AvisoGaraje: ViewModifier {
    @Environment(GarajeModelo.self) private var modelo

    func body(content: Content) -> some View {
        let hay = Binding(get: { modelo.problema != nil }, set: { if !$0 { modelo.problema = nil } })
        content.alert("Mis coches", isPresented: hay, presenting: modelo.problema) { _ in
            Button("Vale", role: .cancel) {}
        } message: { problema in
            switch problema {
            case .danado: Text("No se han podido leer los datos guardados. Se ha apartado el archivo y la lista empieza vacía.")
            case .noSePuedeLeer: Text("No se pueden leer tus datos ahora mismo. Desbloquea el iPhone y vuelve a abrir la app.")
            case .noSePuedeGuardar: Text("No se ha podido guardar. Comprueba que queda espacio en el iPhone.")
            case .lleno: Text("No caben más coches con tu plan.")
            case .datosNoValidos: Text("Revisa los datos: el nombre no puede estar vacío.")
            }
        }
    }
}
