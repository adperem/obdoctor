import Foundation

/// Dirección de un adaptador Wi-Fi. Solo se admite una IPv4 privada (RFC 1918): la app nunca se conecta
/// fuera de la red local del adaptador (ADR-0017 adaptado). Es un ajuste editable porque ningún fabricante
/// documenta la dirección y los usuarios confunden la del iPhone con la del adaptador.
public struct DireccionAdaptador: Sendable, Hashable, CustomStringConvertible {
    public let octetos: [UInt8]
    public let puerto: UInt16

    /// La que usan casi todos los adaptadores Wi-Fi ELM327.
    public static let porDefecto = DireccionAdaptador(octetos: [192, 168, 0, 10], puerto: 35000)

    private init(octetos: [UInt8], puerto: UInt16) {
        self.octetos = octetos
        self.puerto = puerto
    }

    /// Valida lo que escribe el usuario: cuatro números de 0 a 255 sin ceros a la izquierda, dentro de un
    /// rango privado, sin ser la dirección de red ni la de difusión de un /24, y un puerto de 1 a 65535.
    public init?(ip: String, puerto: Int) {
        let partes = ip.trimmingCharacters(in: .whitespaces).split(separator: ".", omittingEmptySubsequences: false)
        guard partes.count == 4, (1...65535).contains(puerto) else { return nil }
        var octetos: [UInt8] = []
        for parte in partes {
            guard
                (1...3).contains(parte.count),
                parte.allSatisfy(\.isASCII), parte.allSatisfy(\.isNumber),
                parte.count == 1 || parte.first != "0",
                let valor = UInt8(parte)
            else { return nil }
            octetos.append(valor)
        }
        guard Self.esPrivada(octetos), octetos[3] != 0, octetos[3] != 255 else { return nil }
        self.init(octetos: octetos, puerto: UInt16(puerto))
    }

    public var ip: String { octetos.map(String.init).joined(separator: ".") }

    public var description: String { "\(ip):\(puerto)" }

    static func esPrivada(_ o: [UInt8]) -> Bool {
        switch (o[0], o[1]) {
        case (10, _): true
        case (172, 16...31): true
        case (192, 168): true
        default: false
        }
    }
}
