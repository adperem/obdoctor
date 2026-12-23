import ObdNucleo

/// Una centralita del coche simulado.
public struct CentralitaSimulada: Sendable, Equatable {
    /// Cabecera con la que responde: "7E8" en CAN de 11 bits, "18DAF110" en CAN de 29 bits y
    /// "486B10" en los protocolos clásicos.
    public var direccion: String
    /// Servicio 01: bytes de datos (A, B, C...) de cada PID. Los PID 00, 20, 40... se calculan solos;
    /// no se ponen aquí.
    public var pids: [UInt8: [UInt8]]
    /// Servicio 02, trama 0: bytes de datos de cada PID congelado.
    public var congelados: [UInt8: [UInt8]]
    public var codigosAlmacenados: [CodigoAveria]
    public var codigosPendientes: [CodigoAveria]
    public var codigosPermanentes: [CodigoAveria]
    /// Servicio 09, PID 02. Nil si esta centralita no lo da.
    public var vin: String?

    public init(
        direccion: String,
        pids: [UInt8: [UInt8]] = [:],
        congelados: [UInt8: [UInt8]] = [:],
        codigosAlmacenados: [CodigoAveria] = [],
        codigosPendientes: [CodigoAveria] = [],
        codigosPermanentes: [CodigoAveria] = [],
        vin: String? = nil
    ) {
        self.direccion = direccion
        self.pids = pids
        self.congelados = congelados
        self.codigosAlmacenados = codigosAlmacenados
        self.codigosPendientes = codigosPendientes
        self.codigosPermanentes = codigosPermanentes
        self.vin = vin
    }
}

/// Un coche con su adaptador, tal como lo ve la app.
public struct CocheSimulado: Sendable, Equatable {
    public var protocolo: Protocolo
    public var centralitas: [CentralitaSimulada]
    public var tensionBateria: Double
    /// Sin contacto, el adaptador no encuentra protocolo: UNABLE TO CONNECT.
    public var contactoPuesto: Bool
    /// Lo que responde a ATI y ATZ. Los clones suelen decir "ELM327 v1.5" o "ELM327 v2.1".
    public var version: String
    /// Rellena las tramas CAN hasta 8 bytes, como hacen muchas centralitas.
    public var rellenoCAN: Bool
    /// El servicio 0A (códigos permanentes) llegó hacia 2010; antes da NO DATA.
    public var admitePermanentes: Bool

    public init(
        protocolo: Protocolo,
        centralitas: [CentralitaSimulada],
        tensionBateria: Double = 12.6,
        contactoPuesto: Bool = true,
        version: String = "ELM327 v1.5",
        rellenoCAN: Bool = false,
        admitePermanentes: Bool = true
    ) {
        self.protocolo = protocolo
        self.centralitas = centralitas
        self.tensionBateria = tensionBateria
        self.contactoPuesto = contactoPuesto
        self.version = version
        self.rellenoCAN = rellenoCAN
        self.admitePermanentes = admitePermanentes
    }

    /// El mismo coche con el contacto puesto y el motor parado: 0 rpm y 12,4 V, sin el alternador.
    public func conMotorParado() -> CocheSimulado {
        var coche = self
        for indice in coche.centralitas.indices {
            if coche.centralitas[indice].pids[0x0C] != nil {
                coche.centralitas[indice].pids[0x0C] = [0x00, 0x00]
            }
            if coche.centralitas[indice].pids[0x42] != nil {
                coche.centralitas[indice].pids[0x42] = [0x30, 0x70]
            }
        }
        return coche
    }
}

/// Coches de ejemplo para los tests y la demostración. Los VIN son inventados.
public extension CocheSimulado {
    /// Gasolina en CAN de 11 bits con el testigo encendido por P0420 (eficiencia del catalizador).
    /// Motor en 7E8 y cambio automático en 7E9.
    static let gasolinaConP0420 = CocheSimulado(
        protocolo: .can11bits500k,
        centralitas: [
            CentralitaSimulada(
                direccion: "7E8",
                pids: [
                    0x01: [0x81, 0x07, 0x65, 0x00],  // testigo, 1 código, chispa, todo completado
                    0x04: [0x33],                    // carga 20 %
                    0x05: [0x7B],                    // 83 °C
                    0x0C: [0x0C, 0x80],              // 800 rpm
                    0x0D: [0x00],                    // parado
                    0x21: [0x00, 0x2A],              // 42 km con el testigo
                    0x31: [0x12, 0x34],              // 4660 km desde el último borrado
                    0x42: [0x37, 0x8C],              // 14,22 V
                    0x4D: [0x00, 0x3C],              // 60 min con el testigo
                    0x4E: [0x12, 0x34],              // 4660 min desde el último borrado
                ],
                congelados: [
                    0x02: [0x04, 0x20],              // código que guardó la trama
                    0x04: [0x73],                    // carga 45 %
                    0x05: [0x7E],                    // 86 °C
                    0x0C: [0x1F, 0x40],              // 2000 rpm
                    0x0D: [0x46],                    // 70 km/h
                ],
                codigosAlmacenados: [CodigoAveria(texto: "P0420")!],
                codigosPermanentes: [CodigoAveria(texto: "P0420")!],
                vin: "VSSZZZ5FZDEM00001"
            ),
            CentralitaSimulada(direccion: "7E9", pids: [0x0D: [0x00]]),
        ]
    )

    /// Diésel en CAN de 11 bits con P2002 (eficiencia del filtro de partículas) y el monitor del FAP sin completar.
    static let dieselConFAP = CocheSimulado(
        protocolo: .can11bits500k,
        centralitas: [
            CentralitaSimulada(
                direccion: "7E8",
                pids: [
                    0x01: [0x81, 0x0F, 0xE3, 0x40],  // testigo, 1 código, compresión, FAP sin completar
                    0x05: [0x82],                    // 90 °C
                    0x0C: [0x0D, 0xAC],              // 875 rpm
                    0x0D: [0x00],
                    0x21: [0x00, 0x0F],
                    0x31: [0x08, 0x00],
                    0x42: [0x37, 0x00],
                    0x4D: [0x00, 0x14],
                    0x4E: [0x08, 0x00],
                ],
                codigosAlmacenados: [CodigoAveria(texto: "P2002")!],
                codigosPendientes: [CodigoAveria(texto: "P2463")!],
                codigosPermanentes: [CodigoAveria(texto: "P2002")!],
                vin: "VF1RFB00DEM000002"
            ),
        ],
        rellenoCAN: true
    )

    /// Gasolina de 2004 en ISO 9141-2 con mezcla pobre (P0171) y un adaptador clon.
    static let clasicoISO9141 = CocheSimulado(
        protocolo: .iso9141,
        centralitas: [
            CentralitaSimulada(
                direccion: "486B10",
                pids: [
                    0x01: [0x81, 0x07, 0x61, 0x00],
                    0x05: [0x78],
                    0x0C: [0x0C, 0x80],
                    0x0D: [0x00],
                    0x21: [0x00, 0x64],
                ],
                codigosAlmacenados: [CodigoAveria(texto: "P0171")!],
                vin: "VF7DEM00000000003"
            ),
        ],
        tensionBateria: 12.1,
        version: "ELM327 v2.1",
        admitePermanentes: false
    )
}
