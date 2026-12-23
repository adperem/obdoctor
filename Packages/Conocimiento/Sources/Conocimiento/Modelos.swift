import Foundation

public enum Gravedad: String, Codable, Sendable, CaseIterable, Comparable {
    case baja
    case media
    case alta
    case critica

    public static func < (a: Gravedad, b: Gravedad) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }
}

/// La respuesta a "¿puedo seguir conduciendo?", de la menos a la más estricta.
public enum Conduccion: String, Codable, Sendable, CaseIterable, Comparable {
    case puedesSeguir = "puedes_seguir"
    case conPrecaucion = "con_precaucion"
    case soloAlTaller = "solo_al_taller"
    case paraYa = "para_ya"

    public static func < (a: Conduccion, b: Conduccion) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }
}

public struct Veredicto: Sendable, Equatable {
    public let gravedad: Gravedad
    public let conduccion: Conduccion

    public init(gravedad: Gravedad, conduccion: Conduccion) {
        self.gravedad = gravedad
        self.conduccion = conduccion
    }
}

/// Quién revisó una ficha y cuándo. Sin revisión, la ficha es un borrador.
public struct Revision: Codable, Sendable, Equatable {
    public let por: String
    public let fecha: String
}

/// De qué commit de OBDex y de qué texto de origen sale una ficha.
public struct OrigenFicha: Codable, Sendable, Equatable {
    public let commit: String
    public let huella: String
}

/// Ficha propia en español. La gravedad y la conducción son la propuesta de quien la escribe: solo se
/// muestran cuando la ficha está revisada y su texto de origen no ha cambiado desde la revisión.
public struct FichaCodigo: Codable, Sendable, Equatable {
    public let codigo: String
    public let titulo: String
    public let resumen: String
    let gravedad: Gravedad
    let conduccion: Conduccion
    /// De más a menos frecuente.
    public let causas: [String]
    public let queRevisar: [String]
    public let paraElTaller: String
    public let revision: Revision?
    public let origen: OrigenFicha

    enum CodingKeys: String, CodingKey {
        case codigo, titulo, resumen, gravedad, conduccion, causas, revision, origen
        case queRevisar = "que_revisar"
        case paraElTaller = "para_el_taller"
    }

    /// Revisada de verdad: con alguien que firma y una fecha con formato válido.
    var tieneRevision: Bool {
        guard let revision else { return false }
        return !revision.por.trimmingCharacters(in: .whitespaces).isEmpty
            && revision.fecha.wholeMatch(of: #/\d{4}-\d{2}-\d{2}/#) != nil
    }
}

public enum Categoria: String, Codable, Sendable {
    case powertrain
    case chassis
    case body
    case network
}

/// Banderas de OBDex. Orientativas: la app nunca las muestra como veredicto.
public struct BanderasOBDex: Codable, Sendable, Equatable {
    public let testigo: Bool?
    public let emisiones: Bool?
    public let cicloDeConduccion: Bool?
    public let modoEmergencia: Bool?

    enum CodingKeys: String, CodingKey {
        case testigo, emisiones
        case cicloDeConduccion = "ciclo_de_conduccion"
        case modoEmergencia = "modo_emergencia"
    }
}

/// Un código genérico tal como sale de OBDex, en inglés.
public struct CodigoOBDex: Codable, Sendable, Equatable {
    public let codigo: String
    public let categoria: Categoria
    public let tituloIngles: String
    public let huella: String
    public let banderas: BanderasOBDex?
    public let relacionados: [String]?

    enum CodingKeys: String, CodingKey {
        case codigo, categoria, huella, banderas, relacionados
        case tituloIngles = "titulo_en"
    }
}

public struct OrigenOBDex: Codable, Sendable, Equatable {
    public let proyecto: String
    public let repositorio: String
    public let commit: String
    public let licencia: String
    /// "Datos de códigos OBD-II: obdex (CC0-1.0)". Va en la pantalla de licencias.
    public let atribucion: String
}

/// Sistema del coche según la primera letra del código.
public enum Sistema: Sendable, Equatable {
    case motor
    case chasis
    case carroceria
    case red

    init?(codigo: String) {
        switch codigo.first {
        case "P": self = .motor
        case "C": self = .chasis
        case "B": self = .carroceria
        case "U": self = .red
        default: return nil
        }
    }
}
