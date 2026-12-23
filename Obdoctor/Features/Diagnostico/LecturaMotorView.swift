import ObdNucleo
import SwiftUI

/// Filas de una `LecturaMotor`. Lo que el coche no da no sale. Son datos, sin valorar si están bien o mal.
struct FilasLecturaMotor: View {
    let lectura: LecturaMotor

    var body: some View {
        if let velocidad = lectura.velocidad {
            LabeledContent("Velocidad") { Text("\(velocidad) km/h") }
        }
        if let revoluciones = lectura.revoluciones {
            LabeledContent("Revoluciones") {
                Text("\(revoluciones, format: .number.precision(.fractionLength(0))) rpm")
            }
        }
        if let temperatura = lectura.temperatura {
            LabeledContent("Temperatura del motor") { Text("\(temperatura) °C") }
        }
        if let carga = lectura.carga {
            LabeledContent("Carga del motor") {
                Text("\(carga, format: .number.precision(.fractionLength(0))) %")
            }
        }
    }
}
