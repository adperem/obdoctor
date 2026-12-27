import Conocimiento
import Foundation
import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Preguntas sobre una avería, contestadas por el modelo del iPhone a partir de su ficha (ADR-0021).
///
/// El modelo solo redacta: la gravedad y el "¿puedo conducir?" los pone la ficha, en la pantalla de atrás.
struct AsistenteView: View {
    let ficha: FichaCodigo
    /// El de la ficha revisada. Se enseña siempre: el modelo no opina sobre esto.
    let veredicto: Veredicto

    @State private var pregunta = ""
    @State private var intercambios: [Intercambio] = []
    @State private var pensando = false

    private struct Intercambio: Identifiable {
        let id = UUID()
        let pregunta: String
        let respuesta: String
    }

    /// Lo bastante corta para que quepa de sobra en el contexto del modelo.
    private static let maximoPregunta = 200

    var body: some View {
        List {
            Section("Lo que dice la ficha") {
                EtiquetaGravedad(gravedad: veredicto.gravedad)
                Text(veredicto.conduccion.consejo)
            }
            disponibilidad
        }
        .navigationTitle(Text(verbatim: ficha.codigo))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var disponibilidad: some View {
        #if canImport(FoundationModels)
        switch SystemLanguageModel.default.availability {
        case .available:
            conversacion
        case .unavailable(let motivo):
            Section {
                Text(explicacion(motivo))
            }
        @unknown default:
            Section {
                Text("El asistente no está disponible ahora mismo.")
            }
        }
        #else
        Section {
            Text("El asistente no está disponible en esta instalación.")
        }
        #endif
    }

    @ViewBuilder
    private var conversacion: some View {
        ForEach(intercambios) { intercambio in
            Section {
                Text(verbatim: intercambio.respuesta)
                    .textSelection(.enabled)
            } header: {
                Text(verbatim: intercambio.pregunta)
            }
        }
        Section {
            TextField("Por ejemplo: ¿cuánto puede costar?", text: $pregunta, axis: .vertical)
                .onChange(of: pregunta) { _, nueva in
                    if nueva.count > Self.maximoPregunta { pregunta = String(nueva.prefix(Self.maximoPregunta)) }
                }
                .accessibilityLabel("Tu pregunta sobre esta avería")
            if pensando {
                FilaEnCurso(texto: "Pensando…")
            } else {
                Button("Preguntar", action: preguntar)
                    .disabled(pregunta.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } footer: {
            Text("Responde tu iPhone, sin internet, a partir de la ficha. Puede equivocarse. Para saber si puedes conducir, vale lo que dice la ficha.")
        }
    }

    private func preguntar() {
        let texto = pregunta.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !texto.isEmpty, !pensando else { return }
        if PreguntaAsistente.pideVeredicto(texto) {
            let respuesta = String(localized: "Eso no lo contesto yo: vale lo que dice la ficha, arriba. Si notas algo raro al conducir, para en cuanto sea seguro.")
            intercambios.append(Intercambio(pregunta: texto, respuesta: respuesta))
            pregunta = ""
            return
        }
        pensando = true
        let instrucciones = Self.instrucciones(ficha)
        Task {
            let respuesta: String
            do {
                respuesta = try await Self.responder(texto, instrucciones: instrucciones)
            } catch {
                respuesta = String(localized: "No he podido contestar a eso. Prueba a preguntarlo de otra forma o consulta a tu taller.")
            }
            intercambios.append(Intercambio(pregunta: texto, respuesta: respuesta))
            pregunta = ""
            pensando = false
        }
    }

    #if canImport(FoundationModels)
    /// Una sesión nueva por pregunta, para que el contexto no crezca.
    private nonisolated static func responder(_ pregunta: String, instrucciones: String) async throws -> String {
        let sesion = LanguageModelSession(instructions: instrucciones)
        return try await sesion.respond(to: pregunta).content
    }
    #else
    private nonisolated static func responder(_ pregunta: String, instrucciones: String) async throws -> String {
        throw CancellationError()
    }
    #endif

    private nonisolated static func instrucciones(_ ficha: FichaCodigo) -> String {
        """
        Eres el ayudante de una app de diagnóstico de coches. Respondes en español de España, de tú, en \
        frases cortas y sin alarmar. Máximo 120 palabras.
        Usa solo la información de esta ficha. Si la respuesta no está en ella, di que no lo sabes y que \
        lo consulte con un taller. No des precios ni cifras que no estén en la ficha.
        No digas nunca si se puede seguir conduciendo ni lo grave que es: eso ya lo muestra la app.
        No expliques cómo anular, engañar o borrar sistemas del coche.

        Ficha del código \(ficha.codigo): \(ficha.titulo)
        Qué pasa: \(ficha.resumen)
        Causas, de más a menos habitual: \(ficha.causas.joined(separator: "; "))
        Qué puede mirar el conductor: \(ficha.queRevisar.joined(separator: "; "))
        Para el taller: \(ficha.paraElTaller)
        """
    }

    #if canImport(FoundationModels)
    private func explicacion(_ motivo: SystemLanguageModel.Availability.UnavailableReason) -> LocalizedStringKey {
        switch motivo {
        case .deviceNotEligible: "Este iPhone no admite Apple Intelligence. La ficha tiene toda la información."
        case .appleIntelligenceNotEnabled: "Activa Apple Intelligence en Ajustes para poder preguntar."
        case .modelNotReady: "El modelo todavía se está descargando. Prueba más tarde."
        @unknown default: "El asistente no está disponible ahora mismo."
        }
    }
    #endif
}
