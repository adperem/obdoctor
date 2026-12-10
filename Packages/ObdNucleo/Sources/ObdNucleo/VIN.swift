import Foundation

/// Número de bastidor. Puede ser un dato personal: su descripción va enmascarada para que no acabe
/// entero en un log por accidente. El valor completo solo se lee a propósito con `valor`.
public struct VIN: Equatable, Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let valor: String

    /// 17 caracteres, letras y números sin I, O ni Q (ISO 3779). El dígito de control no se exige:
    /// en Europa muchos fabricantes no lo usan.
    public init?(_ texto: String) {
        let limpio = texto.uppercased()
        guard limpio.count == 17, limpio.allSatisfy(VIN.caracterValido) else { return nil }
        valor = limpio
    }

    /// Fabricante (WMI) y los tres últimos caracteres; el resto, con asteriscos.
    public var description: String {
        String(valor.prefix(3)) + String(repeating: "*", count: 11) + String(valor.suffix(3))
    }

    public var debugDescription: String { description }

    private static func caracterValido(_ caracter: Character) -> Bool {
        guard caracter.isASCII, caracter.isNumber || caracter.isUppercase else { return false }
        return !"IOQ".contains(caracter)
    }
}

/// Lee el VIN de la respuesta al servicio 09, PID 02.
public enum LectorVIN {
    /// En CAN llega un solo mensaje: 0x49 0x02, el número de elementos (0x01) y los 17 caracteres.
    /// En los protocolos clásicos llegan cinco mensajes: 0x49 0x02, el número de mensaje (1 a 5) y 4 bytes;
    /// el primero va relleno con ceros.
    public static func vin(_ mensajes: [MensajeECU], protocolo: Protocolo) throws(ErrorRespuesta) -> VIN {
        let respuestas = mensajes.filter { $0.datos.count >= 4 && $0.datos[0] == 0x49 && $0.datos[1] == 0x02 }
        guard !respuestas.isEmpty else { throw ErrorRespuesta.servicioInesperado }
        var bytes: [UInt8] = []
        if protocolo.esCAN {
            bytes = Array(respuestas[0].datos.dropFirst(3))
        } else {
            let ecu = respuestas[0].ecu
            for parte in respuestas.filter({ $0.ecu == ecu }).sorted(by: { $0.datos[2] < $1.datos[2] }) {
                bytes.append(contentsOf: parte.datos.dropFirst(3))
            }
        }
        let texto = String(decoding: bytes.filter { $0 != 0 }, as: UTF8.self)
        guard let vin = VIN(texto.trimmingCharacters(in: .whitespaces)) else { throw ErrorRespuesta.vinInvalido }
        return vin
    }
}
