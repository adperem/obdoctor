import Conocimiento
import SwiftUI

/// Las preguntas que se contestan mirando el coche, por zonas.
struct RevisionVisualView: View {
    let puntos: [PuntoInspeccion]
    @Binding var respuestas: [String: RespuestaPunto]

    /// Los grupos en el orden en que aparecen.
    private var grupos: [String] {
        puntos.reduce(into: []) { lista, punto in
            if !lista.contains(punto.grupo) { lista.append(punto.grupo) }
        }
    }

    var body: some View {
        List {
            ForEach(grupos, id: \.self) { grupo in
                Section(Self.titulo(grupo)) {
                    ForEach(puntos.filter { $0.grupo == grupo }) { punto in
                        FilaPunto(punto: punto, respuesta: Binding(
                            get: { respuestas[punto.id] },
                            set: { respuestas[punto.id] = $0 }
                        ))
                    }
                }
            }
            Section {
                Button("Borrar las respuestas", role: .destructive) { respuestas = [:] }
                    .disabled(respuestas.isEmpty)
            }
        }
        .navigationTitle("Revisión visual")
        .navigationBarTitleDisplayMode(.inline)
    }

    private static func titulo(_ grupo: String) -> LocalizedStringKey {
        switch grupo {
        case "testigos": "Testigos del cuadro"
        case "luces": "Luces"
        case "visibilidad": "Cristales y visibilidad"
        case "neumaticos": "Neumáticos"
        case "interior": "Interior y frenos"
        default: "Exterior"
        }
    }
}

private struct FilaPunto: View {
    let punto: PuntoInspeccion
    @Binding var respuesta: RespuestaPunto?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: punto.pregunta)
            Picker(punto.pregunta, selection: $respuesta) {
                Text("Sí").tag(RespuestaPunto?.some(.bien))
                Text("No").tag(RespuestaPunto?.some(.mal))
                Text("Sin mirar").tag(RespuestaPunto?.none)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .padding(.vertical, 4)
    }
}
