/// Valoración orientativa de una batería de 12 V a partir de la tensión en el conector OBD.
///
/// Son los márgenes habituales de una batería de plomo a temperatura templada. El adaptador puede
/// equivocarse en una o dos décimas y no mide la corriente: orienta, no sustituye a un comprobador.
public enum Bateria {
    public enum Reposo: Sendable, Equatable {
        case cargada
        case aMedias
        case baja
        case descargada
    }

    public enum Arranque: Sendable, Equatable {
        case bien
        case justa
        /// La tensión no ha caído: no se ha llegado a ver el arranque.
        case noCaptado
    }

    public enum Alternador: Sendable, Equatable {
        case carga
        /// Muchos coches modernos bajan la carga a propósito en algunos momentos.
        case pocaCarga
        case sobrecarga
    }

    public enum Conclusion: Sendable, Equatable {
        case bien
        /// Cargarla y volver a medir.
        case cargarYRepetir
        /// Descargada o sin fuerza al arrancar: revisarla en un taller.
        case revisarBateria
        case revisarAlternador
        case incompleta
    }

    public static func valorar(reposo voltios: Double) -> Reposo {
        if voltios >= 12.5 { .cargada } else if voltios >= 12.2 { .aMedias } else if voltios >= 12.0 { .baja } else { .descargada }
    }

    /// - Parameters:
    ///   - minimo: la tensión más baja vista mientras se arrancaba.
    ///   - reposo: la tensión antes de arrancar.
    public static func valorar(arranque minimo: Double, reposo: Double) -> Arranque {
        if minimo > reposo - 0.5 { .noCaptado } else if minimo >= 9.6 { .bien } else { .justa }
    }

    public static func valorar(cargando voltios: Double) -> Alternador {
        if voltios > 15.0 { .sobrecarga } else if voltios >= 13.2 { .carga } else { .pocaCarga }
    }

    public static func conclusion(reposo: Double?, minimoArranque: Double?, cargando: Double?) -> Conclusion {
        guard let reposo else { return .incompleta }
        let enReposo = valorar(reposo: reposo)
        let alArrancar = minimoArranque.map { valorar(arranque: $0, reposo: reposo) }
        let alCargar = cargando.map { valorar(cargando: $0) }

        if alCargar == .sobrecarga { return .revisarAlternador }
        if alArrancar == .justa || enReposo == .descargada { return .revisarBateria }
        // Poca carga con la batería baja apunta al alternador; con ella bien, suele ser el ahorro del coche.
        if alCargar == .pocaCarga, enReposo != .cargada { return .revisarAlternador }
        if enReposo == .baja || enReposo == .aMedias { return .cargarYRepetir }
        if alArrancar == nil || alArrancar == .noCaptado || alCargar == nil { return .incompleta }
        return .bien
    }
}
