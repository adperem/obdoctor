import Foundation

/// Categoría del vehículo a efectos de la frecuencia de la ITV.
public enum CategoriaVehiculo: String, Codable, Sendable, CaseIterable {
    /// M1 de uso particular.
    case turismo
    /// N1: furgonetas y derivados de hasta 3.500 kg.
    case furgoneta
    /// Categoría L, menos los ciclomotores.
    case motocicleta
}

/// Frecuencia de la ITV según el artículo 6.1 del RD 920/2017 (texto consolidado de 18/09/2024).
///
/// La fecha que sale de aquí es orientativa: la que vale es la de la tarjeta ITV, porque el plazo se cuenta
/// desde la última inspección favorable.
public enum CalendarioITV {
    /// Meses desde la matriculación hasta la primera inspección.
    public static func mesesHastaLaPrimera(_ categoria: CategoriaVehiculo) -> Int {
        switch categoria {
        case .turismo, .motocicleta: 48
        case .furgoneta: 24
        }
    }

    /// Meses de validez de una inspección pasada cuando el vehículo tenía `edadEnMeses`.
    public static func mesesDeValidez(_ categoria: CategoriaVehiculo, edadEnMeses: Int) -> Int {
        switch categoria {
        case .turismo:
            edadEnMeses < 120 ? 24 : 12
        case .furgoneta:
            if edadEnMeses < 72 { 24 } else if edadEnMeses < 120 { 12 } else { 6 }
        case .motocicleta:
            24
        }
    }

    /// La primera inspección que, por antigüedad, toca hoy o más adelante.
    public static func proximaInspeccion(
        _ categoria: CategoriaVehiculo,
        matriculacion: Date,
        hoy: Date,
        calendario: Calendar = .current
    ) -> Date? {
        let inicio = calendario.startOfDay(for: hoy)
        var meses = mesesHastaLaPrimera(categoria)
        // Tope de 100 años: una fecha de matriculación absurda no puede colgar la app.
        while meses <= 1200 {
            guard let fecha = calendario.date(byAdding: .month, value: meses, to: matriculacion) else { return nil }
            if fecha >= inicio { return fecha }
            meses += mesesDeValidez(categoria, edadEnMeses: meses)
        }
        return nil
    }
}
