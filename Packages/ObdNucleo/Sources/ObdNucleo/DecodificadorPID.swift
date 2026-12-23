/// Tipo de motor según el PID 01 del servicio 01.
public enum TipoEncendido: Sendable, Equatable {
    case chispa
    case compresion
}

/// Monitores de diagnóstico (readiness). La ITV mira si están completados.
public enum Monitor: String, Sendable, CaseIterable {
    // Comunes
    case fallosEncendido
    case sistemaCombustible
    case componentes
    // Gasolina
    case catalizador
    case catalizadorCalefactado
    case evaporacion
    case aireSecundario
    case sondaLambda
    case calentadorSondaLambda
    // Diésel
    case catalizadorNMHC
    case nox
    case presionSobrealimentacion
    case sensorGasesEscape
    case filtroParticulas
    // Los dos
    case egr
}

public struct EstadoMonitor: Equatable, Sendable {
    public let monitor: Monitor
    public let completado: Bool

    public init(monitor: Monitor, completado: Bool) {
        self.monitor = monitor
        self.completado = completado
    }
}

/// PID 01 del servicio 01: testigo, número de códigos y monitores admitidos con su estado.
public struct EstadoDiagnostico: Equatable, Sendable {
    public let testigoEncendido: Bool
    public let numeroCodigos: Int
    public let encendido: TipoEncendido
    /// Solo los monitores que el coche admite.
    public let monitores: [EstadoMonitor]

    public var pendientes: [Monitor] {
        monitores.filter { !$0.completado }.map(\.monitor)
    }
}

/// Fórmulas de los PID del servicio 01 según SAE J1979. Cada función recibe los bytes de datos (A, B, C...)
/// que devuelve `datos(_:pid:)` y falla si faltan.
public enum DecodificadorPID {
    /// Bytes de datos de la respuesta al servicio 01, sin el byte de respuesta (0x41) ni el PID.
    public static func datos(_ mensaje: MensajeECU, pid: UInt8) throws(ErrorRespuesta) -> [UInt8] {
        guard mensaje.datos.count >= 2, mensaje.datos[0] == 0x41 else { throw ErrorRespuesta.servicioInesperado }
        guard mensaje.datos[1] == pid else { throw ErrorRespuesta.pidInesperado }
        return Array(mensaje.datos.dropFirst(2))
    }

    /// Bytes de datos de la respuesta al servicio 02, sin el byte de respuesta (0x42), el PID ni la trama.
    /// Las fórmulas son las mismas que en el servicio 01.
    public static func datosCongelados(_ mensaje: MensajeECU, pid: UInt8, trama: UInt8) throws(ErrorRespuesta) -> [UInt8] {
        guard mensaje.datos.count >= 3, mensaje.datos[0] == 0x42 else { throw ErrorRespuesta.servicioInesperado }
        guard mensaje.datos[1] == pid, mensaje.datos[2] == trama else { throw ErrorRespuesta.pidInesperado }
        return Array(mensaje.datos.dropFirst(3))
    }

    /// PID 00, 20, 40...: los 32 PID siguientes que admite la centralita.
    public static func pidsAdmitidos(base: UInt8, _ d: [UInt8]) throws(ErrorRespuesta) -> Set<UInt8> {
        guard d.count >= 4 else { throw ErrorRespuesta.longitudInvalida }
        var resultado = Set<UInt8>()
        for indice in 0..<32 {
            let pid = Int(base) + indice + 1
            guard pid <= 0xFF else { break }
            if d[indice / 8] & (0x80 >> (indice % 8)) != 0 {
                resultado.insert(UInt8(pid))
            }
        }
        return resultado
    }

    /// PID 01: testigo (MIL), número de códigos y monitores. En el byte B, C y D un bit a 1 en la parte
    /// de estado significa "sin completar".
    public static func estadoDiagnostico(_ d: [UInt8]) throws(ErrorRespuesta) -> EstadoDiagnostico {
        guard d.count >= 4 else { throw ErrorRespuesta.longitudInvalida }
        let (a, b, c, estado) = (d[0], d[1], d[2], d[3])
        let encendido: TipoEncendido = b & 0x08 == 0 ? .chispa : .compresion
        var monitores: [EstadoMonitor] = []
        let comunes: [Monitor] = [.fallosEncendido, .sistemaCombustible, .componentes]
        for (bit, monitor) in comunes.enumerated() where b & (UInt8(1) << bit) != 0 {
            monitores.append(EstadoMonitor(monitor: monitor, completado: b & (UInt8(1) << (bit + 4)) == 0))
        }
        // Bit 0 a 7 del byte C (admitido) y del byte D (sin completar). Nil: reservado u obsoleto.
        let especificos: [Monitor?] = switch encendido {
        case .chispa:
            [.catalizador, .catalizadorCalefactado, .evaporacion, .aireSecundario, nil, .sondaLambda, .calentadorSondaLambda, .egr]
        case .compresion:
            [.catalizadorNMHC, .nox, nil, .presionSobrealimentacion, nil, .sensorGasesEscape, .filtroParticulas, .egr]
        }
        for (bit, monitor) in especificos.enumerated() {
            guard let monitor, c & (UInt8(1) << bit) != 0 else { continue }
            monitores.append(EstadoMonitor(monitor: monitor, completado: estado & (UInt8(1) << bit) == 0))
        }
        return EstadoDiagnostico(
            testigoEncendido: a & 0x80 != 0,
            numeroCodigos: Int(a & 0x7F),
            encendido: encendido,
            monitores: monitores
        )
    }

    /// PID 04: carga calculada del motor, en %.
    public static func cargaMotor(_ d: [UInt8]) throws(ErrorRespuesta) -> Double {
        try Double(byte(d)) * 100 / 255
    }

    /// PID 05: temperatura del refrigerante, en °C.
    public static func temperaturaRefrigerante(_ d: [UInt8]) throws(ErrorRespuesta) -> Int {
        try Int(byte(d)) - 40
    }

    /// PID 0C: revoluciones por minuto.
    public static func revoluciones(_ d: [UInt8]) throws(ErrorRespuesta) -> Double {
        try Double(palabra(d)) / 4
    }

    /// PID 0D: velocidad, en km/h.
    public static func velocidad(_ d: [UInt8]) throws(ErrorRespuesta) -> Int {
        try Int(byte(d))
    }

    /// PID 21 (con el testigo encendido) y 31 (desde el último borrado): distancia, en km.
    public static func kilometros(_ d: [UInt8]) throws(ErrorRespuesta) -> Int {
        try palabra(d)
    }

    /// PID 4D (con el testigo encendido) y 4E (desde el último borrado): tiempo, en minutos.
    public static func minutos(_ d: [UInt8]) throws(ErrorRespuesta) -> Int {
        try palabra(d)
    }

    /// PID 42: tensión del módulo de control, en voltios.
    public static func tensionModulo(_ d: [UInt8]) throws(ErrorRespuesta) -> Double {
        try Double(palabra(d)) / 1000
    }

    /// PID A6: odómetro, en km. Solo lo publican algunos coches recientes.
    public static func odometro(_ d: [UInt8]) throws(ErrorRespuesta) -> Double {
        guard d.count >= 4 else { throw ErrorRespuesta.longitudInvalida }
        let valor = (UInt32(d[0]) << 24) | (UInt32(d[1]) << 16) | (UInt32(d[2]) << 8) | UInt32(d[3])
        return Double(valor) / 10
    }

    private static func byte(_ d: [UInt8]) throws(ErrorRespuesta) -> UInt8 {
        guard let primero = d.first else { throw ErrorRespuesta.longitudInvalida }
        return primero
    }

    private static func palabra(_ d: [UInt8]) throws(ErrorRespuesta) -> Int {
        guard d.count >= 2 else { throw ErrorRespuesta.longitudInvalida }
        return (Int(d[0]) << 8) | Int(d[1])
    }
}
