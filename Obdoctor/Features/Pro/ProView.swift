import StoreKit
import SwiftUI

/// El muro de pago. Nunca tapa el diagnóstico: leer, entender y borrar códigos es gratis.
struct ProView: View {
    @Environment(Tienda.self) private var tienda
    @Environment(\.purchase) private var comprar
    @Environment(\.dismiss) private var cerrar
    @State private var comprando = false

    var body: some View {
        List {
            Section("Con Pro") {
                Label("Hasta 5 coches, con su historial", systemImage: "car.2")
                Label("Aviso de la ITV un mes antes y el informe previo en PDF", systemImage: "checklist")
                Label("Recordatorios de aceite, seguro e impuesto", systemImage: "bell")
                Label("Prueba de la batería", systemImage: "minus.plus.batteryblock")
                Label("Gráficas de los datos en vivo y exportarlos", systemImage: "chart.xyaxis.line")
                Label("Preguntas sobre cada avería, respondidas en tu iPhone", systemImage: "bubble.left.and.text.bubble.right")
                Label("Informe de compraventa a mitad de precio", systemImage: "doc.text.magnifyingglass")
            }

            if tienda.esPro {
                Section {
                    Label("Ya tienes Pro", systemImage: "checkmark.seal.fill")
                }
            } else {
                Section {
                    if tienda.productos.isEmpty {
                        Text("Las compras no están disponibles en esta instalación o no hay conexión con la App Store.")
                            .foregroundStyle(.secondary)
                        Button("Volver a intentarlo") {
                            Task { await tienda.cargarProductos() }
                        }
                    }
                    if let anual = tienda.proAnual {
                        botonCompra(anual, titulo: "Pro anual", detalle: detalleAnual(anual))
                    }
                    if let siempre = tienda.proSiempre {
                        botonCompra(siempre, titulo: "Pro para siempre", detalle: String(localized: "Un solo pago, sin renovaciones."))
                    }
                } footer: {
                    Text("La suscripción anual se renueva sola salvo que la canceles al menos 24 horas antes de que termine el periodo. Se gestiona y se cancela en Ajustes, en tu cuenta de Apple.")
                }
            }

            Section {
                if !Tienda.todoIncluido {
                    Button("Restaurar compras") {
                        Task { await tienda.restaurar() }
                    }
                }
                Link("Condiciones de uso", destination: Tienda.condiciones)
            }
        }
        .navigationTitle("Obdoctor Pro")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(comprando)
        .avisoTienda()
    }

    private func detalleAnual(_ producto: Product) -> String {
        if producto.subscription?.introductoryOffer?.paymentMode == .freeTrial {
            return String(localized: "Prueba gratis de 7 días y después, una vez al año.")
        }
        return String(localized: "Se cobra una vez al año.")
    }

    private func botonCompra(_ producto: Product, titulo: LocalizedStringKey, detalle: String) -> some View {
        Button {
            comprando = true
            Task {
                do {
                    await tienda.terminar(try await comprar(producto))
                } catch {
                    tienda.problema = .fallo
                }
                comprando = false
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(titulo).font(.headline)
                    Text(verbatim: detalle).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Text(verbatim: producto.displayPrice).font(.headline)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension Tienda {
    /// El contrato de licencia estándar de Apple. Lo abre Safari.
    static let condiciones = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}

private struct AvisoTienda: ViewModifier {
    @Environment(Tienda.self) private var tienda

    func body(content: Content) -> some View {
        let hay = Binding(get: { tienda.problema != nil }, set: { if !$0 { tienda.problema = nil } })
        content.alert("Compra", isPresented: hay, presenting: tienda.problema) { _ in
            Button("Vale", role: .cancel) {}
        } message: { problema in
            switch problema {
            case .pendiente: Text("La compra está pendiente de aprobación. Se activará sola cuando se apruebe.")
            case .fallo: Text("No se ha podido completar. Vuelve a intentarlo.")
            case .sinCompras: Text("No hay compras de Pro en tu cuenta de Apple.")
            }
        }
    }
}

extension View {
    func avisoTienda() -> some View {
        modifier(AvisoTienda())
    }
}

/// Enseña el contenido con Pro y, sin él, una invitación que lleva al muro de pago.
struct SoloPro<Contenido: View>: View {
    @Environment(Tienda.self) private var tienda
    let titulo: LocalizedStringKey
    @ViewBuilder let contenido: () -> Contenido

    var body: some View {
        if tienda.esPro {
            contenido()
        } else {
            NavigationLink {
                ProView()
            } label: {
                Label(titulo, systemImage: "lock")
            }
        }
    }
}

#Preview {
    NavigationStack {
        ProView()
    }
    .environment(Tienda())
}
