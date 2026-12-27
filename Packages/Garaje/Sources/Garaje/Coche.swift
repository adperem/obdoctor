import Conocimiento
import Foundation
import ObdNucleo

public enum Combustible: String, Codable, Sendable, CaseIterable {
    case gasolina
    case diesel
    case hibrido
    case gas
    case electrico
}

/// Lo que se guarda de una lectura del coche, para el historial. Sin el VIN: ya está en la ficha del coche.
public struct EscaneoGuardado: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var fecha: Date
    public var almacenados: [String]
    public var pendientes: [String]
    public var permanentes: [String]
    public var testigo: Bool?
    public var monitoresSinCompletar: [String]
    public var kilometrosDesdeBorrado: Int?
    public var kilometrosConTestigo: Int?

    public init(
        id: UUID = UUID(),
        fecha: Date,
        almacenados: [String] = [],
        pendientes: [String] = [],
        permanentes: [String] = [],
        testigo: Bool? = nil,
        monitoresSinCompletar: [String] = [],
        kilometrosDesdeBorrado: Int? = nil,
        kilometrosConTestigo: Int? = nil
    ) {
        self.id = id
        self.fecha = fecha
        self.almacenados = almacenados
        self.pendientes = pendientes
        self.permanentes = permanentes
        self.testigo = testigo
        self.monitoresSinCompletar = monitoresSinCompletar
        self.kilometrosDesdeBorrado = kilometrosDesdeBorrado
        self.kilometrosConTestigo = kilometrosConTestigo
    }

    public init(resultado: ResultadoEscaneo, fecha: Date) {
        func textos(_ grupos: [CodigosDeECU]) -> [String] {
            Set(grupos.flatMap(\.codigos)).sorted().map(\.texto)
        }
        self.init(
            fecha: fecha,
            almacenados: textos(resultado.almacenados),
            pendientes: textos(resultado.pendientes),
            permanentes: textos(resultado.permanentes ?? []),
            testigo: resultado.estado?.testigoEncendido,
            monitoresSinCompletar: resultado.estado?.pendientes.map(\.rawValue) ?? [],
            kilometrosDesdeBorrado: resultado.kilometrosDesdeBorrado,
            kilometrosConTestigo: resultado.kilometrosConTestigo
        )
    }

    /// Todos los códigos de la lectura, sin repetir y ordenados.
    public var codigos: [String] {
        Set(almacenados + pendientes + permanentes).sorted()
    }
}

public enum TipoRecordatorio: String, Codable, Sendable, CaseIterable {
    case aceite
    case revision
    case seguro
    case impuesto
    case otro
}

/// Un recordatorio que pone el usuario, por fecha, por kilómetros o por las dos cosas.
/// La ITV no va aquí: sale de la ficha del coche.
public struct Recordatorio: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var tipo: TipoRecordatorio
    public var nota: String
    public var fecha: Date?
    public var kilometros: Int?

    public init(id: UUID = UUID(), tipo: TipoRecordatorio, nota: String = "", fecha: Date? = nil, kilometros: Int? = nil) {
        self.id = id
        self.tipo = tipo
        self.nota = nota
        self.fecha = fecha
        self.kilometros = kilometros
    }

    public var estaCompleto: Bool { fecha != nil || kilometros != nil }
}

public struct FechaITV: Sendable, Equatable {
    public let fecha: Date
    /// Calculada por antigüedad y no copiada de la tarjeta ITV.
    public let estimada: Bool
}

public struct Coche: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var nombre: String
    public var categoria: CategoriaVehiculo
    public var combustible: Combustible
    public var matriculacion: Date?
    /// La fecha de la tarjeta ITV. Manda sobre el cálculo.
    public var itvCaduca: Date?
    public var vin: String?
    public var kilometros: Int?
    /// El más reciente primero.
    public var escaneos: [EscaneoGuardado]
    public var recordatorios: [Recordatorio]

    public init(
        id: UUID = UUID(),
        nombre: String,
        categoria: CategoriaVehiculo = .turismo,
        combustible: Combustible = .gasolina,
        matriculacion: Date? = nil,
        itvCaduca: Date? = nil,
        vin: String? = nil,
        kilometros: Int? = nil,
        escaneos: [EscaneoGuardado] = [],
        recordatorios: [Recordatorio] = []
    ) {
        self.id = id
        self.nombre = nombre
        self.categoria = categoria
        self.combustible = combustible
        self.matriculacion = matriculacion
        self.itvCaduca = itvCaduca
        self.vin = vin
        self.kilometros = kilometros
        self.escaneos = escaneos
        self.recordatorios = recordatorios
    }

    /// Nil si no hay fecha de la tarjeta ni de matriculación.
    public func proximaITV(hoy: Date, calendario: Calendar = .current) -> FechaITV? {
        if let itvCaduca {
            return FechaITV(fecha: itvCaduca, estimada: false)
        }
        guard let matriculacion,
              let fecha = CalendarioITV.proximaInspeccion(categoria, matriculacion: matriculacion, hoy: hoy, calendario: calendario)
        else { return nil }
        return FechaITV(fecha: fecha, estimada: true)
    }

    /// La lectura anterior más reciente en la que ya salió el código. `excluyendo` es la que se está mirando.
    public func vezAnterior(_ codigo: String, excluyendo: UUID? = nil) -> Date? {
        escaneos
            .filter { $0.id != excluyendo && $0.codigos.contains(codigo) }
            .map(\.fecha)
            .max()
    }
}
