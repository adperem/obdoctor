/// Parte un envío en trozos que caben en una escritura Bluetooth LE.
public enum Troceador {
    /// Mínimo garantizado por Bluetooth LE: MTU de 23 bytes menos 3 de cabecera. Se usa si el sistema no
    /// da un tamaño válido.
    public static let tamanoMinimo = 20

    public static func trozos(_ bytes: [UInt8], maximo: Int) -> [[UInt8]] {
        let tamano = maximo > 0 ? maximo : tamanoMinimo
        return stride(from: 0, to: bytes.count, by: tamano).map { inicio in
            Array(bytes[inicio..<min(inicio + tamano, bytes.count)])
        }
    }

    /// Tamaño de cada trozo a partir de `maximumWriteValueLength(for:)` de los dos tipos de escritura.
    /// iOS puede dar 512 con respuesta aunque el MTU negociado sea menor; el valor sin respuesta refleja el
    /// MTU real (según el fabricante del OBDLink CX, sin contrastar). Por eso, con respuesta, el mínimo.
    public static func tamanoTrozo(tipo: TipoEscritura, conRespuesta: Int, sinRespuesta: Int) -> Int {
        let tamano: Int
        switch tipo {
        case .conRespuesta:
            let validos = [conRespuesta, sinRespuesta].filter { $0 > 0 }
            tamano = validos.min() ?? 0
        case .sinRespuesta:
            tamano = sinRespuesta
        }
        return tamano > 0 ? tamano : tamanoMinimo
    }
}
