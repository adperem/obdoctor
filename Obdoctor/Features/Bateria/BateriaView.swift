import Conocimiento
import ObdTransporte
import SwiftUI

/// Prueba de la batería de 12 V en tres medidas: en reposo, al arrancar y cargando.
struct BateriaView: View {
    @Environment(SesionDiagnostico.self) private var sesion

    @State private var reposo: Double?
    @State private var minimoArranque: Double?
    @State private var cargando: Double?
    @State private var midiendo: Paso?
    @State private var indicacion: LocalizedStringKey?

    private enum Paso {
        case reposo
        case arranque
        case carga
    }

    private static let segundosDeArranque = 15

    var body: some View {
        List {
            // Sin coche de demostración: un resultado inventado sobre la batería solo confundiría.
            SeccionesConexion(permiteDemostracion: false)
            if sesion.estaConectada, sesion.tipo == .demo {
                Section {
                    Text("La batería no se prueba con el coche de demostración. Desconecta y conecta un adaptador.")
                }
            } else if sesion.estaConectada {
                seccionReposo
                seccionArranque
                seccionCarga
                seccionConclusion
            }
        }
        .navigationTitle("Batería")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var seccionReposo: some View {
        Section {
            if let reposo {
                LabeledContent("En reposo") { Text(voltios(reposo)) }
                Text(texto(Bateria.valorar(reposo: reposo)))
            }
            boton("Medir en reposo", paso: .reposo) {
                guard let medida = await sesion.medirBateria(durante: .seconds(3)) else { return }
                if let revoluciones = medida.revoluciones, revoluciones > 0 {
                    indicacion = "El motor está en marcha. Páralo, deja el contacto puesto y vuelve a medir."
                    return
                }
                reposo = medida.media
                minimoArranque = nil
                cargando = nil
            }
        } header: {
            Text("1. Motor parado")
        } footer: {
            Text("Contacto puesto y luces apagadas. Sale más fiable si el coche lleva parado unas horas.")
        }
    }

    private var seccionArranque: some View {
        Section {
            if let minimoArranque, let reposo {
                LabeledContent("Mínimo al arrancar") { Text(voltios(minimoArranque)) }
                Text(texto(Bateria.valorar(arranque: minimoArranque, reposo: reposo)))
            }
            if midiendo == .arranque {
                Label("Arranca el motor ahora", systemImage: "key.fill")
                    .font(.headline)
            }
            boton("Empezar y arrancar", paso: .arranque) {
                guard let medida = await sesion.medirBateria(durante: .seconds(Self.segundosDeArranque), cada: .milliseconds(50)) else { return }
                minimoArranque = medida.minima
            }
            .disabled(reposo == nil)
        } header: {
            Text("2. Al arrancar")
        } footer: {
            Text("Pulsa el botón y arranca antes de \(Self.segundosDeArranque) segundos. En un híbrido esta medida no dice nada.")
        }
    }

    private var seccionCarga: some View {
        Section {
            if let cargando {
                LabeledContent("Con el motor en marcha") { Text(voltios(cargando)) }
                Text(texto(Bateria.valorar(cargando: cargando)))
            }
            boton("Medir la carga", paso: .carga) {
                guard let medida = await sesion.medirBateria(durante: .seconds(5)) else { return }
                if medida.revoluciones == 0 {
                    indicacion = "El motor está parado. Arráncalo y vuelve a medir."
                    return
                }
                cargando = medida.media
            }
            .disabled(reposo == nil)
        } header: {
            Text("3. Cargando")
        } footer: {
            if let indicacion {
                Text(indicacion)
            }
        }
    }

    private var seccionConclusion: some View {
        Section {
            if reposo != nil {
                Text(texto(Bateria.conclusion(reposo: reposo, minimoArranque: minimoArranque, cargando: cargando)))
                    .font(.headline)
            }
        } footer: {
            Text("Es orientativo: el adaptador no mide la corriente y puede equivocarse en una o dos décimas. Haz las medidas al aire libre o con buena ventilación.")
        }
    }

    @ViewBuilder
    private func boton(_ titulo: LocalizedStringKey, paso: Paso, _ accion: @escaping @MainActor () async -> Void) -> some View {
        if midiendo == paso {
            HStack {
                FilaEnCurso(texto: "Midiendo…")
                Spacer()
                if let tension = sesion.tensionMedida {
                    Text(voltios(tension)).monospacedDigit()
                }
            }
        } else {
            Button(titulo) {
                indicacion = nil
                midiendo = paso
                Task {
                    await accion()
                    midiendo = nil
                }
            }
            .disabled(sesion.fase != .conectada)
        }
    }

    private func voltios(_ valor: Double) -> String {
        "\(valor.formatted(.number.precision(.fractionLength(1)))) V"
    }

    private func texto(_ reposo: Bateria.Reposo) -> LocalizedStringKey {
        switch reposo {
        case .cargada: "Bien cargada."
        case .aMedias: "A media carga."
        case .baja: "Baja."
        case .descargada: "Descargada."
        }
    }

    private func texto(_ arranque: Bateria.Arranque) -> LocalizedStringKey {
        switch arranque {
        case .bien: "Aguanta bien el arranque."
        case .justa: "Cae demasiado al arrancar."
        case .noCaptado: "No se ha visto el arranque. Repite la medida y arranca mientras mide."
        }
    }

    private func texto(_ alternador: Bateria.Alternador) -> LocalizedStringKey {
        switch alternador {
        case .carga: "El alternador carga."
        case .pocaCarga: "Poca carga. Algunos coches modernos la bajan a propósito en ciertos momentos."
        case .sobrecarga: "Carga demasiado alta."
        }
    }

    private func texto(_ conclusion: Bateria.Conclusion) -> LocalizedStringKey {
        switch conclusion {
        case .bien: "La batería y la carga parecen estar bien."
        case .cargarYRepetir: "Cárgala o haz un trayecto largo y vuelve a medir."
        case .revisarBateria: "Que te comprueben la batería: puede dejarte tirado."
        case .revisarAlternador: "Que te comprueben el sistema de carga."
        case .incompleta: "Completa las tres medidas para una conclusión."
        }
    }
}

#Preview {
    NavigationStack {
        BateriaView()
    }
    .environment(SesionDiagnostico())
}
