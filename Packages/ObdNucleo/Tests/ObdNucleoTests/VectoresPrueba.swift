/// Respuestas de ejemplo construidas byte a byte según el formato del ELM327 con ATH1 y ATS0.
/// Cuando haya capturas de coches reales, se añaden junto a estas y no las sustituyen.
enum VectoresPrueba {
    /// VIN "WVWZZZ1JZXW000001" en CAN de 11 bits: primera trama con 20 bytes y dos consecutivas.
    static let vinCAN = [
        "7E81014490201575657",   // 10 14 | 49 02 01 W V W
        "7E8215A5A5A314A5A58",   // 21    | Z Z Z 1 J Z X
        "7E82257303030303031",   // 22    | W 0 0 0 0 0 1
    ]

    /// El mismo VIN en ISO 9141-2: cinco mensajes con su número, el segundo antes que el primero.
    /// El último byte de cada línea es el checksum, que no se interpreta.
    static let vinClasico = [
        "486B1049020256575A5A00",  // 2: V W Z Z
        "486B104902010000005700",  // 1: relleno y W
        "486B104902035A314A5A00",  // 3: Z 1 J Z
        "486B104902045857303000",  // 4: X W 0 0
        "486B104902053030303100",  // 5: 0 0 0 1
    ]

    static let vinEsperado = "WVWZZZ1JZXW000001"
}
