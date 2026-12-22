import Foundation

/// Todo lo que la app puede pedir al adaptador. No hay forma de enviar un texto libre: el canal solo
/// acepta un `ComandoAutorizado`, que devuelve `ListaBlanca.autorizar` (ADR-0020, solo lectura).
public enum Comando: Sendable, Equatable {
    /// ATZ: reinicia el adaptador y devuelve su versión.
    case reiniciar
    /// ATE0: sin eco del comando.
    case ecoDesactivado
    /// ATL0: sin salto de línea tras el retorno de carro.
    case saltosDeLineaDesactivados
    /// ATS0: sin espacios entre bytes. Menos bytes por Bluetooth y menos BUFFER FULL; el análisis admite los dos formatos.
    case espaciosDesactivados
    /// ATH1: cabeceras visibles, para saber qué centralita responde.
    case cabecerasActivadas
    /// ATSP0: el adaptador busca el protocolo del coche.
    case protocoloAutomatico
    /// ATDPN: número del protocolo en uso.
    case describirProtocoloNumero
    /// ATI: versión que declara el adaptador.
    case version
    /// ATRV: tensión en el conector, que es la de la batería.
    case tensionBateria
    /// Servicio 01: datos actuales del PID indicado.
    case datosActuales(pid: UInt8)
    /// Servicio 02: datos congelados (freeze frame) del PID y la trama indicados.
    case datosCongelados(pid: UInt8, trama: UInt8)
    /// Servicio 03: códigos almacenados.
    case codigosAlmacenados
    /// Servicio 07: códigos pendientes.
    case codigosPendientes
    /// Servicio 0A: códigos permanentes.
    case codigosPermanentes
    /// Servicio 09: información del vehículo (VIN, calibraciones).
    case informacionVehiculo(pid: UInt8)
    /// Servicio 04: borra los códigos y reinicia los monitores. Solo con la confirmación del usuario.
    case borrarCodigos(ConfirmacionBorrado)

    /// Texto ELM327 del comando, sin el retorno de carro. Interno: fuera del paquete solo se obtiene
    /// a través de la lista blanca.
    var texto: String {
        switch self {
        case .reiniciar: "ATZ"
        case .ecoDesactivado: "ATE0"
        case .saltosDeLineaDesactivados: "ATL0"
        case .espaciosDesactivados: "ATS0"
        case .cabecerasActivadas: "ATH1"
        case .protocoloAutomatico: "ATSP0"
        case .describirProtocoloNumero: "ATDPN"
        case .version: "ATI"
        case .tensionBateria: "ATRV"
        case .datosActuales(let pid): "01" + Hex.texto(pid)
        case .datosCongelados(let pid, let trama): "02" + Hex.texto(pid) + Hex.texto(trama)
        case .codigosAlmacenados: "03"
        case .codigosPendientes: "07"
        case .codigosPermanentes: "0A"
        case .informacionVehiculo(let pid): "09" + Hex.texto(pid)
        case .borrarCodigos: "04"
        }
    }
}

/// Prueba de que el usuario ha visto los códigos y ha confirmado borrarlos. La crea la interfaz en el
/// momento en que el usuario acepta, y caduca a los `ListaBlanca.vigenciaConfirmacion` segundos.
public struct ConfirmacionBorrado: Sendable, Equatable {
    public let momento: Date
    public let codigosMostrados: [CodigoAveria]
    /// El usuario dice que el motor está parado. Solo cuenta si el coche no da las revoluciones: si las
    /// da, manda lo que diga el coche.
    public let motorParadoConfirmado: Bool

    public init(momento: Date, codigosMostrados: [CodigoAveria], motorParadoConfirmado: Bool = false) {
        self.momento = momento
        self.codigosMostrados = codigosMostrados
        self.motorParadoConfirmado = motorParadoConfirmado
    }
}

public enum ErrorListaBlanca: Error, Equatable, Sendable {
    /// La confirmación es de hace más de `vigenciaConfirmacion` segundos, o de un momento futuro.
    case confirmacionCaducada
    /// Borrar sin códigos solo reiniciaría los monitores, y eso es justo lo que delata un borrado en la ITV.
    case sinCodigosQueBorrar
    case comandoNoPermitido
}

/// Comando que ya ha pasado por la lista blanca. Solo lo crea `ListaBlanca.autorizar`: un transporte
/// de fuera del paquete no puede fabricar uno con un texto cualquiera.
public struct ComandoAutorizado: Sendable, Equatable {
    /// Texto ELM327 sin el retorno de carro, que añade el canal.
    public let texto: String

    init(texto: String) {
        self.texto = texto
    }
}

/// Única puerta de salida hacia el coche (ADR-0020).
public enum ListaBlanca {
    public static let vigenciaConfirmacion: TimeInterval = 60

    private static let comandosAT: Set<String> = ["ATZ", "ATE0", "ATL0", "ATS0", "ATH1", "ATSP0", "ATDPN", "ATI", "ATRV"]

    /// Autoriza un comando para enviarlo al adaptador.
    public static func autorizar(_ comando: Comando, ahora: Date) throws(ErrorListaBlanca) -> ComandoAutorizado {
        if case .borrarCodigos(let confirmacion) = comando {
            guard !confirmacion.codigosMostrados.isEmpty else { throw ErrorListaBlanca.sinCodigosQueBorrar }
            let transcurrido = ahora.timeIntervalSince(confirmacion.momento)
            guard transcurrido >= 0, transcurrido <= vigenciaConfirmacion else {
                throw ErrorListaBlanca.confirmacionCaducada
            }
            return ComandoAutorizado(texto: comando.texto)
        }
        let texto = comando.texto
        guard permite(texto) else { throw ErrorListaBlanca.comandoNoPermitido }
        return ComandoAutorizado(texto: texto)
    }

    /// Comprueba un texto suelto. Nunca permite el servicio 04: un texto no lleva confirmación.
    /// Lo usan `autorizar` y los tests, que repasan con ella todo lo que recibe el simulador.
    public static func permite(_ texto: String) -> Bool {
        let compacto = texto.uppercased().filter { $0 != " " }
        if comandosAT.contains(compacto) { return true }
        guard let bytes = Hex.bytes(compacto), let servicio = bytes.first else { return false }
        switch servicio {
        case 0x01, 0x09: return bytes.count == 2
        case 0x02: return bytes.count == 3
        case 0x03, 0x07, 0x0A: return bytes.count == 1
        default: return false
        }
    }
}
