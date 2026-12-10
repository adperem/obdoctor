/// Servicio y características de un modelo de adaptador Bluetooth LE.
///
/// Los adaptadores no comparten un servicio estándar: cada fabricante usa el suyo. Solo se conecta a
/// los perfiles de esta tabla (perfil cerrado), y la tabla se amplía con capturas de adaptadores reales.
/// Los UUID son cadenas en mayúsculas, como las da `CBUUID.uuidString` para los de 16 bits.
public struct PerfilBLE: Sendable, Hashable {
    public let servicio: String
    public let notificacion: String
    public let escritura: String
    public let descripcion: String

    public init(servicio: String, notificacion: String, escritura: String, descripcion: String) {
        self.servicio = servicio.uppercased()
        self.notificacion = notificacion.uppercased()
        self.escritura = escritura.uppercased()
        self.descripcion = descripcion
    }

    /// Perfiles conocidos. Solo el primero está documentado por su fabricante; los otros dos salen de
    /// código abierto y foros, y quedan por confirmar con una captura del adaptador.
    public static let conocidos: [PerfilBLE] = [
        PerfilBLE(servicio: "FFF0", notificacion: "FFF1", escritura: "FFF2",
                  descripcion: "OBDLink CX (documentado por el fabricante)"),
        PerfilBLE(servicio: "FFE0", notificacion: "FFE1", escritura: "FFE1",
                  descripcion: "Clones con una sola característica para leer y escribir (sin confirmar)"),
        PerfilBLE(servicio: "18F0", notificacion: "2AF0", escritura: "2AF1",
                  descripcion: "Vgate iCar Pro y similares (sin confirmar)"),
    ]

    public static var servicios: [String] { conocidos.map(\.servicio) }

    public static func perfil(paraServicio uuid: String) -> PerfilBLE? {
        let buscado = uuid.uppercased()
        return conocidos.first { $0.servicio == buscado }
    }
}

/// Propiedades de una característica, sin depender de Core Bluetooth para poder probar la elección.
public struct PropiedadesCaracteristica: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let notifica = PropiedadesCaracteristica(rawValue: 1 << 0)
    public static let indica = PropiedadesCaracteristica(rawValue: 1 << 1)
    public static let escribe = PropiedadesCaracteristica(rawValue: 1 << 2)
    public static let escribeSinRespuesta = PropiedadesCaracteristica(rawValue: 1 << 3)
}

public struct CaracteristicaDescubierta: Sendable, Hashable {
    public let uuid: String
    public let propiedades: PropiedadesCaracteristica

    public init(uuid: String, propiedades: PropiedadesCaracteristica) {
        self.uuid = uuid.uppercased()
        self.propiedades = propiedades
    }
}

public enum TipoEscritura: Sendable, Equatable {
    case conRespuesta
    case sinRespuesta

    /// Sale de las propiedades de la característica, nunca se supone. Si admite las dos, con respuesta:
    /// la pila Bluetooth confirma cada trozo. Se cambiará solo si una medición con un adaptador concreto
    /// demuestra que sin respuesta mejora la latencia de forma que importe.
    public static func elegir(_ propiedades: PropiedadesCaracteristica) -> TipoEscritura? {
        if propiedades.contains(.escribe) { return .conRespuesta }
        if propiedades.contains(.escribeSinRespuesta) { return .sinRespuesta }
        return nil
    }
}

/// Lo necesario para hablar con un adaptador ya descubierto.
public struct ConfiguracionBLE: Sendable, Equatable {
    public let perfil: PerfilBLE
    public let tipoEscritura: TipoEscritura
}

extension PerfilBLE {
    /// La configuración, si las características descubiertas en el servicio encajan con el perfil: una que
    /// notifica o indica y otra (o la misma) en la que se puede escribir.
    public func configuracion(caracteristicas: [CaracteristicaDescubierta]) -> ConfiguracionBLE? {
        guard
            let lectura = caracteristicas.first(where: { $0.uuid == notificacion }),
            !lectura.propiedades.isDisjoint(with: [.notifica, .indica]),
            let escrita = caracteristicas.first(where: { $0.uuid == escritura }),
            let tipo = TipoEscritura.elegir(escrita.propiedades)
        else { return nil }
        return ConfiguracionBLE(perfil: self, tipoEscritura: tipo)
    }
}
