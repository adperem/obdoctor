import Foundation
import ObdNucleo

public enum ErrorGaraje: Error, Equatable, Sendable {
    /// No caben más coches con el plan actual.
    case lleno
    case nombreVacio
    case cocheNoEncontrado
}

/// Todos los coches del usuario y cuál es el activo.
public struct Garaje: Codable, Sendable, Equatable {
    public static let versionActual = 1
    public static let cochesGratis = 1
    public static let cochesPro = 5
    /// Lecturas que se guardan de cada coche.
    public static let maximoEscaneos = 100

    public var version: Int
    public private(set) var coches: [Coche]
    public private(set) var activoId: UUID?

    public init() {
        version = Self.versionActual
        coches = []
        activoId = nil
    }

    public var activo: Coche? {
        coches.first { $0.id == activoId } ?? coches.first
    }

    public func coche(_ id: UUID) -> Coche? {
        coches.first { $0.id == id }
    }

    /// El coche cuyo bastidor coincide con el leído de la centralita.
    public func coche(vin: VIN) -> Coche? {
        coches.first { $0.vin.flatMap(Garaje.normalizarVIN) == vin.valor }
    }

    /// El bastidor tal como lo escribe una persona, sin espacios ni guiones y en mayúsculas.
    public static func normalizarVIN(_ texto: String) -> String? {
        let limpio = texto.uppercased().filter { $0.isLetter || $0.isNumber }
        return limpio.isEmpty ? nil : limpio
    }

    public mutating func activar(_ id: UUID) {
        if coches.contains(where: { $0.id == id }) {
            activoId = id
        }
    }

    public mutating func anadir(_ coche: Coche, limite: Int) throws(ErrorGaraje) {
        guard coches.count < limite else { throw ErrorGaraje.lleno }
        var nuevo = coche
        nuevo.nombre = coche.nombre.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !nuevo.nombre.isEmpty else { throw ErrorGaraje.nombreVacio }
        coches.append(nuevo)
        activoId = nuevo.id
    }

    public mutating func actualizar(_ coche: Coche) throws(ErrorGaraje) {
        guard let indice = coches.firstIndex(where: { $0.id == coche.id }) else { throw ErrorGaraje.cocheNoEncontrado }
        var nuevo = coche
        nuevo.nombre = coche.nombre.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !nuevo.nombre.isEmpty else { throw ErrorGaraje.nombreVacio }
        coches[indice] = nuevo
    }

    /// Borra el coche con su historial y sus recordatorios.
    public mutating func eliminar(_ id: UUID) {
        coches.removeAll { $0.id == id }
        if activoId == id {
            activoId = coches.first?.id
        }
    }

    public mutating func guardar(_ escaneo: EscaneoGuardado, en id: UUID) throws(ErrorGaraje) {
        guard let indice = coches.firstIndex(where: { $0.id == id }) else { throw ErrorGaraje.cocheNoEncontrado }
        coches[indice].escaneos.removeAll { $0.id == escaneo.id }
        coches[indice].escaneos.append(escaneo)
        coches[indice].escaneos.sort { $0.fecha > $1.fecha }
        if coches[indice].escaneos.count > Self.maximoEscaneos {
            coches[indice].escaneos.removeLast(coches[indice].escaneos.count - Self.maximoEscaneos)
        }
    }
}
