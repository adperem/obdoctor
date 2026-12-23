/// Cómo está el motor en un momento dado: ahora mismo (servicio 01) o al guardarse una avería (servicio 02).
/// Nil en lo que el coche no da.
public struct LecturaMotor: Equatable, Sendable {
    /// Carga calculada, en %.
    public let carga: Double?
    /// Temperatura del refrigerante, en °C.
    public let temperatura: Int?
    public let revoluciones: Double?
    /// En km/h.
    public let velocidad: Int?

    public init(carga: Double? = nil, temperatura: Int? = nil, revoluciones: Double? = nil, velocidad: Int? = nil) {
        self.carga = carga
        self.temperatura = temperatura
        self.revoluciones = revoluciones
        self.velocidad = velocidad
    }

    public var estaVacia: Bool {
        carga == nil && temperatura == nil && revoluciones == nil && velocidad == nil
    }
}

/// Datos que guardó una centralita en el momento de registrar una avería (freeze frame, trama 0).
public struct DatosCongelados: Equatable, Sendable {
    public let ecu: String
    /// El código que hizo guardar los datos.
    public let codigo: CodigoAveria
    public let lectura: LecturaMotor

    public init(ecu: String, codigo: CodigoAveria, lectura: LecturaMotor) {
        self.ecu = ecu
        self.codigo = codigo
        self.lectura = lectura
    }
}

/// Una lectura de los datos en vivo.
public struct LecturaEnVivo: Equatable, Sendable {
    public let motor: LecturaMotor
    /// De la centralita o, si no la da, del adaptador. En voltios.
    public let tension: Double?

    public init(motor: LecturaMotor, tension: Double? = nil) {
        self.motor = motor
        self.tension = tension
    }

    /// En movimiento solo se lee la velocidad: no hay nada que mirar conduciendo.
    public var enMovimiento: Bool { (motor.velocidad ?? 0) > 0 }
}
