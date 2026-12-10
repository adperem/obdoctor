import Foundation

/// Protocolos OBD-II que puede usar el coche, con el número que devuelve ATDPN.
/// SAE J1939 (A) y los protocolos de usuario (B y C) no son de turismos y no se admiten.
public enum Protocolo: Character, Sendable, CaseIterable {
    case sae1850PWM = "1"
    case sae1850VPW = "2"
    case iso9141 = "3"
    case kwp2000Lento = "4"
    case kwp2000Rapido = "5"
    case can11bits500k = "6"
    case can29bits500k = "7"
    case can11bits250k = "8"
    case can29bits250k = "9"

    /// Respuesta de ATDPN: "6", o "A6" si el adaptador lo encontró en modo automático.
    public init?(respuestaDPN texto: String) {
        var limpio = texto.trimmingCharacters(in: .whitespaces).uppercased()
        if limpio.count == 2, limpio.hasPrefix("A") { limpio.removeFirst() }
        guard limpio.count == 1, let caracter = limpio.first, let protocolo = Protocolo(rawValue: caracter) else {
            return nil
        }
        self = protocolo
    }

    public var esCAN: Bool {
        switch self {
        case .can11bits500k, .can29bits500k, .can11bits250k, .can29bits250k: true
        default: false
        }
    }

    /// Caracteres de la cabecera al principio de cada línea con ATH1 y sin espacios.
    var caracteresCabecera: Int {
        switch self {
        case .can11bits500k, .can11bits250k: 3
        case .can29bits500k, .can29bits250k: 8
        default: 6
        }
    }
}
