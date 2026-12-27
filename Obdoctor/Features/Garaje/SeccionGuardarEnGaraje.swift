import Garaje
import ObdNucleo
import ObdTransporte
import SwiftUI

/// Guardar la lectura en el historial del coche que toca.
struct SeccionGuardarEnGaraje: View {
    let resultado: ResultadoEscaneo

    @Environment(GarajeModelo.self) private var modelo
    @Environment(SesionDiagnostico.self) private var sesion
    @State private var anadiendo = false

    /// El coche con ese bastidor; si no lo hay, el activo.
    private var coche: Coche? {
        resultado.vin.flatMap { modelo.garaje.coche(vin: $0) } ?? modelo.garaje.activo
    }

    private var esOtroBastidor: Bool {
        guard let leido = resultado.vin, let guardado = coche?.vin else { return false }
        return Garaje.normalizarVIN(guardado) != leido.valor
    }

    var body: some View {
        Section {
            if sesion.tipoResultado == .demo {
                Text("Las lecturas de demostración no se guardan.")
                    .foregroundStyle(.secondary)
            } else if let coche, let fecha = sesion.fechaResultado {
                if coche.escaneos.contains(where: { $0.fecha == fecha }) {
                    Label("Guardado en \(coche.nombre)", systemImage: "checkmark.circle")
                } else {
                    Button("Guardar en \(coche.nombre)", systemImage: "square.and.arrow.down") {
                        guardar(en: coche, fecha: fecha)
                    }
                }
            } else {
                Button("Añadir mi coche para guardar el historial", systemImage: "plus") {
                    anadiendo = true
                }
            }
        } footer: {
            if sesion.tipoResultado != .demo, esOtroBastidor, let coche {
                Text("Ojo: el bastidor de este coche no es el de \(coche.nombre).")
            }
        }
        .sheet(isPresented: $anadiendo) {
            CocheEditorView(coche: nil)
        }
    }

    private func guardar(en coche: Coche, fecha: Date) {
        var actualizado = coche
        if actualizado.vin == nil {
            actualizado.vin = resultado.vin?.valor
        }
        if !esOtroBastidor, let odometro = resultado.odometro {
            actualizado.kilometros = Int(odometro.rounded())
        }
        let escaneo = EscaneoGuardado(resultado: resultado, fecha: fecha)
        modelo.cambiar { garaje in
            try garaje.actualizar(actualizado)
            try garaje.guardar(escaneo, en: actualizado.id)
        }
    }
}
