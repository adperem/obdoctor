/// Mensaje completo de una centralita, ya sin cabecera, PCI ni checksum.
public struct MensajeECU: Equatable, Sendable {
    /// Cabecera del emisor tal como la muestra el adaptador: "7E8", "18DAF110" o "486B10".
    public let ecu: String
    /// Empieza por el byte de respuesta del servicio (0x41, 0x43, 0x49...).
    public let datos: [UInt8]

    public init(ecu: String, datos: [UInt8]) {
        self.ecu = ecu
        self.datos = datos
    }
}

public enum ErrorTrama: Error, Equatable, Sendable {
    case lineaInvalida
    case longitudInvalida
    case secuenciaInvalida
    case mensajeIncompleto
}

/// Junta las líneas del adaptador en mensajes por centralita. Requiere cabeceras activadas (ATH1).
///
/// - CAN (ISO 15765-4): cada línea es cabecera, PCI y hasta 7 bytes. Trama única (0x0N), primera trama
///   (0x1N con la longitud total) y tramas consecutivas (0x2N con el número de secuencia). Los bytes de
///   relleno se descartan con la longitud del PCI.
/// - Clásicos (SAE J1850, ISO 9141-2 y KWP2000): cada línea es un mensaje con 3 bytes de cabecera,
///   los datos y un byte de checksum al final, que el adaptador ya ha comprobado.
///   Pendiente de confirmar con capturas de coches reales.
public enum Ensamblador {
    /// Máximo de ISO-TP: 12 bits de longitud.
    public static let longitudMaximaMensaje = 4095

    public static func mensajes(_ lineas: [String], protocolo: Protocolo) throws(ErrorTrama) -> [MensajeECU] {
        if protocolo.esCAN {
            return try mensajesCAN(lineas, caracteresCabecera: protocolo.caracteresCabecera)
        }
        return try mensajesClasicos(lineas)
    }

    private struct MensajeEnCurso {
        var esperado: Int
        var datos: [UInt8]
        var siguienteSecuencia: UInt8
    }

    private static func mensajesCAN(_ lineas: [String], caracteresCabecera: Int) throws(ErrorTrama) -> [MensajeECU] {
        var resultado: [MensajeECU] = []
        var enCurso: [String: MensajeEnCurso] = [:]
        for linea in lineas {
            guard linea.count > caracteresCabecera else { throw ErrorTrama.lineaInvalida }
            let ecu = String(linea.prefix(caracteresCabecera))
            guard let bytes = Hex.bytes(String(linea.dropFirst(caracteresCabecera))), let pci = bytes.first else {
                throw ErrorTrama.lineaInvalida
            }
            switch pci >> 4 {
            case 0x0:
                let longitud = Int(pci & 0x0F)
                guard longitud >= 1, bytes.count >= 1 + longitud else { throw ErrorTrama.longitudInvalida }
                resultado.append(MensajeECU(ecu: ecu, datos: Array(bytes[1...longitud])))
            case 0x1:
                guard bytes.count >= 2 else { throw ErrorTrama.longitudInvalida }
                let longitud = (Int(pci & 0x0F) << 8) | Int(bytes[1])
                guard longitud > 7, longitud <= longitudMaximaMensaje else { throw ErrorTrama.longitudInvalida }
                enCurso[ecu] = MensajeEnCurso(esperado: longitud, datos: Array(bytes.dropFirst(2)), siguienteSecuencia: 1)
            case 0x2:
                guard var mensaje = enCurso[ecu], pci & 0x0F == mensaje.siguienteSecuencia else {
                    throw ErrorTrama.secuenciaInvalida
                }
                mensaje.datos.append(contentsOf: bytes.dropFirst())
                mensaje.siguienteSecuencia = (mensaje.siguienteSecuencia + 1) & 0x0F
                if mensaje.datos.count >= mensaje.esperado {
                    resultado.append(MensajeECU(ecu: ecu, datos: Array(mensaje.datos.prefix(mensaje.esperado))))
                    enCurso[ecu] = nil
                } else {
                    enCurso[ecu] = mensaje
                }
            default:
                throw ErrorTrama.lineaInvalida
            }
        }
        guard enCurso.isEmpty else { throw ErrorTrama.mensajeIncompleto }
        return resultado
    }

    private static func mensajesClasicos(_ lineas: [String]) throws(ErrorTrama) -> [MensajeECU] {
        var resultado: [MensajeECU] = []
        for linea in lineas {
            // 3 de cabecera, al menos 1 de datos y 1 de checksum.
            guard let bytes = Hex.bytes(linea), bytes.count >= 5 else { throw ErrorTrama.lineaInvalida }
            resultado.append(MensajeECU(ecu: String(linea.prefix(6)), datos: Array(bytes[3..<(bytes.count - 1)])))
        }
        return resultado
    }
}
