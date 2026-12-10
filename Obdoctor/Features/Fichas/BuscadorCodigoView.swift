import ObdNucleo
import SwiftUI

/// Escribes el código que te dio el taller o que viste en otro lector y abre su ficha. Sin adaptador.
struct BuscadorCodigoView: View {
    @State private var texto = ""
    @State private var abierto: String?

    private var codigo: CodigoAveria? { CodigoAveria(texto: texto.trimmingCharacters(in: .whitespaces)) }

    var body: some View {
        Form {
            Section {
                TextField("P0420", text: $texto)
                    .font(.title3.monospaced())
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit(abrir)
                    .onChange(of: texto) { _, nuevo in
                        if nuevo.count > 5 { texto = String(nuevo.prefix(5)) }
                    }
                    .accessibilityLabel("Código de avería")
                Button("Ver la ficha", action: abrir)
                    .disabled(codigo == nil)
            } footer: {
                Text("Una letra (P, C, B o U) y cuatro cifras, como P0420.")
            }
        }
        .navigationTitle("Buscar un código")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $abierto) { codigo in
            FichaView(codigo: codigo)
        }
    }

    private func abrir() {
        if let codigo { abierto = codigo.texto }
    }
}
