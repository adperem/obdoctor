import Conocimiento
import SwiftUI

/// Licencias de los datos y del código de terceros que van en la app (ADR-0024). Tiene que decir lo mismo
/// que `docs/licencias.md`: al añadir un paquete, su licencia va también aquí.
/// El repositorio es texto y no un enlace: la app no abre direcciones que vienen de los datos.
struct LicenciasView: View {
    @Environment(\.conocimiento) private var conocimiento

    var body: some View {
        List {
            Section {
                if let conocimiento {
                    datos(conocimiento)
                } else {
                    ProgressView()
                }
            } header: {
                Text("Códigos de avería")
            } footer: {
                Text("Los títulos en inglés salen de estos datos. Las fichas y las traducciones al español son de Obdoctor.")
            }
            Section("Reglas de la ITV") {
                Text("Real Decreto 920/2017, texto consolidado del Boletín Oficial del Estado.")
            }
            Section("Código de terceros") {
                Text("La app no incluye código de terceros.")
            }
        }
        .navigationTitle("Licencias")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func datos(_ conocimiento: BaseConocimiento) -> some View {
        let origen = conocimiento.origen
        Text(verbatim: origen.atribucion)
            .font(.headline)
        Text("Sus autores los han dedicado al dominio público: se pueden usar libremente.")
        LabeledContent("Licencia") { Text(verbatim: origen.licencia) }
        LabeledContent("Códigos incluidos") { Text(conocimiento.numeroCodigos, format: .number) }
        LabeledContent("Versión") {
            Text(verbatim: String(origen.commit.prefix(7)))
                .font(.body.monospaced())
        }
        VStack(alignment: .leading, spacing: 4) {
            Text("Repositorio")
            Text(verbatim: origen.repositorio)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack {
        LicenciasView()
    }
    .environment(\.conocimiento, try? BaseConocimiento.cargar())
}
