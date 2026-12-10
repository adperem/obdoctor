import ObdNucleo

/// Fallo que el canal simulado devuelve en lugar de pasar el comando al adaptador.
public enum FalloSimulado: Sendable, Equatable {
    case tiempoAgotado
    case desconexion
    /// Texto en bruto, como lo escribiría el adaptador ("BUFFER FULL\r\r>", "?\r\r>").
    case respuesta(String)
}

/// Canal con un ELM327 simulado. Lo usan los tests del escáner y el coche de demostración.
public actor CanalSimulado: CanalELM {
    public private(set) var simulador: SimuladorELM327
    private var fallos: [String: [FalloSimulado]] = [:]

    public init(coche: CocheSimulado) {
        simulador = SimuladorELM327(coche: coche)
    }

    /// Programa un fallo para la próxima vez que llegue `texto` (por ejemplo "03" o "ATH1").
    /// Varios fallos para el mismo texto se consumen en orden.
    public func programar(_ fallo: FalloSimulado, para texto: String) {
        fallos[texto, default: []].append(fallo)
    }

    public var comandosRecibidos: [String] {
        simulador.comandosRecibidos
    }

    public func enviar(_ comando: ComandoAutorizado, tiempoMaximo: Duration) async throws(ErrorCanal) -> String {
        if var cola = fallos[comando.texto], !cola.isEmpty {
            let fallo = cola.removeFirst()
            fallos[comando.texto] = cola
            switch fallo {
            case .tiempoAgotado: throw ErrorCanal.tiempoAgotado
            case .desconexion: throw ErrorCanal.desconectado
            case .respuesta(let texto): return texto
            }
        }
        return simulador.procesar(comando.texto + "\r")
    }
}
