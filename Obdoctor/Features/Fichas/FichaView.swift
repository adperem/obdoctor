import Conocimiento
import SwiftUI

extension EnvironmentValues {
    /// Nil mientras carga, o si los datos incluidos no se pudieron leer.
    @Entry var conocimiento: BaseConocimiento? = nil
}

/// Ficha de un código: qué pasa, si puedes conducir, causas y qué decir al taller.
/// La gravedad y el "¿puedo conducir?" solo salen de fichas revisadas.
struct FichaView: View {
    let codigo: String
    @Environment(\.conocimiento) private var conocimiento

    var body: some View {
        List {
            if let conocimiento {
                contenido(conocimiento.explicacion(de: codigo), origen: conocimiento.origen)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(Text(verbatim: codigo))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func contenido(_ explicacion: Explicacion, origen: OrigenOBDex) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: explicacion.codigo)
                    .font(.title2.monospaced().bold())
                TituloExplicacion(explicacion: explicacion)
                    .font(.headline)
                if let sistema = explicacion.sistema {
                    Text(sistema.nombre)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if explicacion.nivel == .borrador {
                    Label("Ficha en revisión", systemImage: "pencil.and.list.clipboard")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }

        Section("¿Puedo seguir conduciendo?") {
            if let veredicto = explicacion.veredicto {
                EtiquetaGravedad(gravedad: veredicto.gravedad)
                Text(veredicto.conduccion.consejo)
            } else {
                Text("Todavía no podemos decirte si es seguro seguir con este código.")
                Text("Si notas tirones, humo, olor a quemado, la temperatura del motor alta o el testigo parpadeando, para en cuanto puedas hacerlo con seguridad. Si no, llévalo al taller pronto.")
            }
        }

        if let ficha = explicacion.ficha {
            Section("Qué pasa") {
                Text(ficha.resumen)
            }
            Section {
                ForEach(Array(ficha.causas.enumerated()), id: \.offset) { indice, causa in
                    Label {
                        Text(causa)
                    } icon: {
                        Text(verbatim: "\(indice + 1)")
                            .font(.body.monospacedDigit())
                    }
                }
            } header: {
                Text("Causas más habituales")
            } footer: {
                Text("De la más a la menos frecuente.")
            }
            Section("Qué puedes mirar tú") {
                ForEach(ficha.queRevisar, id: \.self) { Text($0) }
            }
            Section("Para el taller") {
                Text(ficha.paraElTaller)
                    .textSelection(.enabled)
            }
            // Solo sobre fichas revisadas: el asistente no puede apoyarse en un borrador.
            if let veredicto = explicacion.veredicto {
                Section {
                    SoloPro(titulo: "Preguntar sobre esta avería con Pro") {
                        NavigationLink {
                            AsistenteView(ficha: ficha, veredicto: veredicto)
                        } label: {
                            Label("Preguntar sobre esta avería", systemImage: "bubble.left.and.text.bubble.right")
                        }
                    }
                }
            }
        } else {
            Section {
                switch explicacion.nivel {
                case .basica:
                    Text("Todavía no tenemos la ficha de este código.")
                default:
                    Text("No es un código genérico: lo define cada fabricante. Tu taller puede consultarlo con el equipo de la marca.")
                }
            }
        }

        if explicacion.tituloAutomatico != nil, let obdex = explicacion.obdex {
            Section {
                TituloEnIngles(obdex: obdex)
                    .textSelection(.enabled)
            } header: {
                Text("Para el taller")
            } footer: {
                Text("Es la descripción técnica original, en inglés. Si no cuadra con la traducción, vale esta.")
            }
        }

        Section {
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Obdoctor informa, no sustituye la revisión de un taller.")
                Text(verbatim: origen.atribucion)
            }
        }
    }
}

/// Título de la ficha; si no hay, la traducción automática, siempre con su aviso; si tampoco, el de OBDex en inglés.
struct TituloExplicacion: View {
    let explicacion: Explicacion

    var body: some View {
        if let ficha = explicacion.ficha {
            Text(ficha.titulo)
        } else if let titulo = explicacion.tituloAutomatico {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: titulo)
                Text("Traducción automática, sin revisar")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } else if let obdex = explicacion.obdex {
            TituloEnIngles(obdex: obdex)
        } else {
            Text("Código del fabricante")
        }
    }
}

private struct TituloEnIngles: View {
    let obdex: CodigoOBDex

    var body: some View {
        Text(verbatim: obdex.tituloIngles)
            .environment(\.locale, Locale(identifier: "en"))
            .accessibilityLabel(Text("En inglés: \(obdex.tituloIngles)"))
    }
}

/// Gravedad siempre con texto e icono, nunca solo con color.
struct EtiquetaGravedad: View {
    let gravedad: Gravedad

    var body: some View {
        Label {
            Text(gravedad.nombre).bold()
        } icon: {
            Image(systemName: gravedad.icono)
                .foregroundStyle(gravedad.color)
        }
    }
}

extension Gravedad {
    var nombre: LocalizedStringKey {
        switch self {
        case .baja: "Gravedad baja"
        case .media: "Gravedad media"
        case .alta: "Gravedad alta"
        case .critica: "Gravedad crítica"
        }
    }

    var icono: String {
        switch self {
        case .baja: "info.circle.fill"
        case .media: "exclamationmark.circle.fill"
        case .alta: "exclamationmark.triangle.fill"
        case .critica: "xmark.octagon.fill"
        }
    }

    var color: Color {
        switch self {
        case .baja: .blue
        case .media: .yellow
        case .alta: .orange
        case .critica: .red
        }
    }
}

extension Conduccion {
    var consejo: LocalizedStringKey {
        switch self {
        case .puedesSeguir: "Puedes seguir conduciendo. Llévalo al taller cuando te venga bien."
        case .conPrecaucion: "Puedes conducir con cuidado. Llévalo al taller pronto."
        case .soloAlTaller: "Conduce solo lo justo para llegar al taller."
        case .paraYa: "Para en cuanto puedas hacerlo con seguridad y pide asistencia."
        }
    }
}

extension Sistema {
    var nombre: LocalizedStringKey {
        switch self {
        case .motor: "Motor y cambio"
        case .chasis: "Chasis: frenos, suspensión y dirección"
        case .carroceria: "Carrocería: airbag, luces y confort"
        case .red: "Comunicación entre centralitas"
        }
    }
}
