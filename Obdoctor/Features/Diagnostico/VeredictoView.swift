import Conocimiento
import ObdNucleo
import ObdTransporte
import SwiftUI

/// "¿Puedo seguir conduciendo?" para el coche entero. Sale de las fichas revisadas, siempre con texto.
struct SeccionVeredicto: View {
    @Environment(\.conocimiento) private var conocimiento
    @Environment(SesionDiagnostico.self) private var sesion
    let resultado: ResultadoEscaneo

    var body: some View {
        if let conocimiento {
            let general = conocimiento.veredictoGeneral(de: resultado, testigoParpadea: sesion.testigoParpadea)
            Section("¿Puedo seguir conduciendo?") {
                VeredictoGeneralView(general: general)
            }
            if general.hayFallosDeEncendido {
                PreguntaParpadeo()
            }
        }
    }
}

private struct VeredictoGeneralView: View {
    let general: VeredictoGeneral

    var body: some View {
        switch general.respuesta {
        case .segunFichas(let veredicto):
            Frase(texto: veredicto.conduccion.consejo, icono: veredicto.gravedad.icono, color: veredicto.gravedad.color)
            EtiquetaGravedad(gravedad: veredicto.gravedad)
            PorCodigos(codigos: general.codigosDecisivos)
            if !general.codigosSinValorar.isEmpty {
                SinValorar(codigos: general.codigosSinValorar)
            }
        case .testigoParpadeando:
            Frase(
                texto: "Para en cuanto puedas hacerlo con seguridad y pide asistencia.",
                icono: Gravedad.critica.icono,
                color: Gravedad.critica.color
            )
            Text("El motor está fallando y el combustible sin quemar puede dañar el catalizador en pocos kilómetros.")
            PorCodigos(codigos: general.codigosDecisivos)
        case .sinValorar:
            Frase(texto: "No podemos decirte si es seguro seguir. Llévalo al taller pronto.", icono: "questionmark.circle.fill", color: .orange)
            SinValorar(codigos: general.codigosSinValorar)
            SenalesDeParar()
        case .averiaSinCodigo:
            Frase(texto: "El coche avisa de una avería, pero no ha dado el código.", icono: "questionmark.circle.fill", color: .orange)
            Text("Vuelve a leerlo. Si sigue igual, llévalo al taller pronto.")
            SenalesDeParar()
        case .sinDatos:
            Frase(texto: "El coche no ha dado códigos ni ha dicho si el testigo está encendido.", icono: "questionmark.circle.fill", color: .orange)
            Text("Si ves un testigo encendido en el cuadro, llévalo al taller.")
            SenalesDeParar()
        case .sinAverias:
            Frase(texto: "No hay averías guardadas.", icono: "checkmark.circle.fill", color: .green)
            Text("Esta lectura no siempre ve los frenos, el airbag o la dirección. Si tienes otro testigo encendido, mira el manual del coche o pregunta en un taller.")
        }
    }
}

private struct Frase: View {
    let texto: LocalizedStringKey
    let icono: String
    let color: Color

    var body: some View {
        Label {
            Text(texto)
        } icon: {
            Image(systemName: icono)
                .foregroundStyle(color)
                .accessibilityHidden(true)
        }
        .font(.headline)
        .padding(.vertical, 4)
    }
}

private struct PorCodigos: View {
    let codigos: [CodigoAveria]

    var body: some View {
        Text("Por \(codigos.listaDeTextos).")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

private struct SinValorar: View {
    let codigos: [CodigoAveria]

    var body: some View {
        Text("Todavía no podemos valorar \(codigos.listaDeTextos).")
    }
}

/// Lo mismo que dice la ficha de un código sin revisar.
private struct SenalesDeParar: View {
    var body: some View {
        Text("Si notas tirones, humo, olor a quemado, la temperatura del motor alta o el testigo parpadeando, para en cuanto puedas hacerlo con seguridad.")
    }
}

/// Solo con fallos de encendido. Contestar que no parpadea no suaviza el veredicto.
private struct PreguntaParpadeo: View {
    @Environment(SesionDiagnostico.self) private var sesion

    var body: some View {
        @Bindable var sesion = sesion
        Section {
            Picker("¿El testigo del motor parpadea?", selection: $sesion.testigoParpadea) {
                Text("Sí, parpadea o ha parpadeado").tag(Bool?.some(true))
                Text("No, está fijo").tag(Bool?.some(false))
                Text("No lo sé").tag(Bool?.none)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("¿El testigo del motor parpadea?")
        } footer: {
            Text("El coche tiene fallos de encendido y no nos dice si el testigo parpadea. Cuenta cómo estaba con el motor en marcha, no solo con el contacto puesto.")
        }
    }
}

private extension [CodigoAveria] {
    /// "P0420 y P0171", con las normas del idioma del usuario.
    var listaDeTextos: String {
        map(\.texto).formatted(.list(type: .and))
    }
}
