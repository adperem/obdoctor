/// Conversión entre texto hexadecimal y bytes, sin Foundation y sin aceptar nada que no sea hexadecimal.
/// Visible para el simulador del mismo paquete, no para la app.
package enum Hex {
    private static let digitos: [Character] = Array("0123456789ABCDEF")

    /// Bytes de un texto hexadecimal sin espacios. Nil si la longitud es impar o hay un carácter no hexadecimal.
    package static func bytes(_ texto: String) -> [UInt8]? {
        let caracteres = Array(texto.utf8)
        guard caracteres.count % 2 == 0 else { return nil }
        var resultado: [UInt8] = []
        resultado.reserveCapacity(caracteres.count / 2)
        var i = 0
        while i < caracteres.count {
            guard let alto = valor(caracteres[i]), let bajo = valor(caracteres[i + 1]) else { return nil }
            resultado.append((alto << 4) | bajo)
            i += 2
        }
        return resultado
    }

    /// Dos dígitos hexadecimales en mayúsculas.
    package static func texto(_ byte: UInt8) -> String {
        String([digitos[Int(byte >> 4)], digitos[Int(byte & 0x0F)]])
    }

    /// Un dígito hexadecimal en mayúsculas para un valor de 0 a 15.
    package static func digito(_ valor: UInt8) -> String {
        String(digitos[Int(valor & 0x0F)])
    }

    private static func valor(_ caracter: UInt8) -> UInt8? {
        switch caracter {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): caracter - UInt8(ascii: "0")
        case UInt8(ascii: "A")...UInt8(ascii: "F"): caracter - UInt8(ascii: "A") + 10
        case UInt8(ascii: "a")...UInt8(ascii: "f"): caracter - UInt8(ascii: "a") + 10
        default: nil
        }
    }
}
