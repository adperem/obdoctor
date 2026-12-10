/// Código de avería de cinco caracteres según SAE J2012: letra del sistema, tipo (0 a 3) y tres dígitos hexadecimales.
public struct CodigoAveria: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let texto: String

    /// Desde los dos bytes de la respuesta. Nil para 0x0000, que es relleno y no un código.
    public init?(_ alto: UInt8, _ bajo: UInt8) {
        guard alto != 0 || bajo != 0 else { return nil }
        let sistemas = ["P", "C", "B", "U"]
        texto = sistemas[Int(alto >> 6)] + String((alto >> 4) & 0x03) + Hex.digito(alto & 0x0F) + Hex.texto(bajo)
    }

    /// Desde un texto como "P0420". Nil si no tiene el formato.
    public init?(texto: String) {
        let caracteres = Array(texto.uppercased())
        guard caracteres.count == 5,
              "PCBU".contains(caracteres[0]),
              "0123".contains(caracteres[1]),
              caracteres[2...].allSatisfy({ $0.isASCII && $0.isHexDigit })
        else { return nil }
        self.texto = String(caracteres)
    }

    /// Los dos bytes con los que viaja el código: el inverso de `init?(_:_:)`.
    public var bytes: [UInt8] {
        let caracteres = Array(texto)
        let sistemas: [Character] = ["P", "C", "B", "U"]
        let sistema = UInt8(sistemas.firstIndex(of: caracteres[0]) ?? 0)
        let tipo = UInt8(String(caracteres[1])) ?? 0
        let tercero = UInt8(String(caracteres[2]), radix: 16) ?? 0
        let bajo = UInt8(String(caracteres[3...4]), radix: 16) ?? 0
        return [(sistema << 6) | (tipo << 4) | tercero, bajo]
    }

    public var description: String { texto }

    public static func < (izquierda: CodigoAveria, derecha: CodigoAveria) -> Bool {
        izquierda.texto < derecha.texto
    }
}

/// Códigos que devuelve una centralita.
public struct CodigosDeECU: Equatable, Sendable {
    public let ecu: String
    public let codigos: [CodigoAveria]

    public init(ecu: String, codigos: [CodigoAveria]) {
        self.ecu = ecu
        self.codigos = codigos
    }
}

public enum ErrorRespuesta: Error, Equatable, Sendable {
    case servicioInesperado
    case pidInesperado
    case longitudInvalida
    case vinInvalido
}

/// Lee las respuestas a los servicios 03 (almacenados), 07 (pendientes) y 0A (permanentes).
public enum LectorCodigos {
    /// En CAN, el primer byte tras el de respuesta es el número de códigos. En los protocolos clásicos
    /// cada mensaje lleva tres códigos, rellenos con 0x0000 si hay menos.
    public static func codigos(
        _ mensajes: [MensajeECU],
        servicio: UInt8,
        protocolo: Protocolo
    ) throws(ErrorRespuesta) -> [CodigosDeECU] {
        guard [0x03, 0x07, 0x0A].contains(servicio) else { throw ErrorRespuesta.servicioInesperado }
        let respuesta = servicio + 0x40
        var orden: [String] = []
        var porECU: [String: [CodigoAveria]] = [:]
        for mensaje in mensajes {
            guard mensaje.datos.first == respuesta else { throw ErrorRespuesta.servicioInesperado }
            var pares = Array(mensaje.datos.dropFirst())
            if protocolo.esCAN {
                guard let numero = pares.first else { throw ErrorRespuesta.longitudInvalida }
                pares.removeFirst()
                guard pares.count >= Int(numero) * 2 else { throw ErrorRespuesta.longitudInvalida }
                pares = Array(pares.prefix(Int(numero) * 2))
            } else {
                guard pares.count % 2 == 0 else { throw ErrorRespuesta.longitudInvalida }
            }
            if porECU[mensaje.ecu] == nil {
                orden.append(mensaje.ecu)
                porECU[mensaje.ecu] = []
            }
            var indice = 0
            while indice + 1 < pares.count {
                if let codigo = CodigoAveria(pares[indice], pares[indice + 1]), porECU[mensaje.ecu]?.contains(codigo) == false {
                    porECU[mensaje.ecu]?.append(codigo)
                }
                indice += 2
            }
        }
        return orden.map { CodigosDeECU(ecu: $0, codigos: porECU[$0] ?? []) }
    }
}
