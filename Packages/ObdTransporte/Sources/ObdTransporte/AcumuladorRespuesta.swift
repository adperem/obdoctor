import ObdNucleo

/// Junta los trozos que llegan del adaptador hasta el prompt `>`, que marca el final de cada respuesta.
///
/// Por Bluetooth LE una respuesta llega partida en notificaciones que no coinciden con las líneas, y por
/// Wi-Fi en lecturas de tamaño arbitrario. El búfer está acotado: un adaptador que no manda nunca el
/// prompt no puede hacerlo crecer sin límite.
public struct AcumuladorRespuesta: Sendable {
    public enum Resultado: Equatable, Sendable {
        case incompleta
        /// Texto hasta el prompt incluido, listo para `RespuestaELM`.
        case completa(String)
        /// Se superó el límite sin llegar al prompt. El búfer se vacía.
        case demasiadoLarga
    }

    public let limite: Int
    private var pendiente: [UInt8] = []

    public init(limite: Int = RespuestaELM.longitudMaxima) {
        self.limite = max(1, limite)
    }

    public var estaVacio: Bool { pendiente.isEmpty }

    /// Añade un trozo. Los bytes 00 espurios del ELM327 se descartan aquí.
    /// Si el trozo trae algo después del prompt, se guarda para la respuesta siguiente.
    public mutating func anadir(_ trozo: [UInt8]) -> Resultado {
        pendiente.append(contentsOf: trozo.lazy.filter { $0 != 0 })
        if let fin = pendiente.firstIndex(of: AcumuladorRespuesta.prompt) {
            // Bytes no ASCII se convierten en el carácter de sustitución: RespuestaELM los rechazará.
            let respuesta = String(decoding: pendiente[...fin], as: UTF8.self)
            pendiente.removeSubrange(...fin)
            return .completa(respuesta)
        }
        if pendiente.count > limite {
            pendiente.removeAll()
            return .demasiadoLarga
        }
        return .incompleta
    }

    public mutating func vaciar() {
        pendiente.removeAll(keepingCapacity: true)
    }

    static let prompt = UInt8(ascii: ">")
}
