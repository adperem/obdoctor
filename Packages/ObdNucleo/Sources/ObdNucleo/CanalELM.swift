/// Fallos del canal con el adaptador, sea Bluetooth LE, Wi-Fi o el de demostración.
public enum ErrorCanal: Error, Equatable, Sendable {
    /// No llegó el prompt ">" a tiempo.
    case tiempoAgotado
    /// Se perdió la conexión con el adaptador.
    case desconectado
    /// Llegaron más datos de los que puede ocupar una respuesta: se corta para no agotar memoria.
    case respuestaDemasiadoLarga
}

/// Canal de texto con un ELM327. Lo implementan los transportes de `ObdTransporte` y el simulador.
///
/// Solo acepta comandos autorizados por `ListaBlanca`: no hay forma de enviar un texto libre al coche.
/// Un comando cada vez: el ELM327 no admite peticiones solapadas.
public protocol CanalELM: Sendable {
    /// Escribe `comando.texto` seguido de un retorno de carro y devuelve lo recibido hasta el prompt ">", incluido.
    func enviar(_ comando: ComandoAutorizado, tiempoMaximo: Duration) async throws(ErrorCanal) -> String
}
