import Conocimiento
import Foundation
import ObdNucleo
import SwiftUI

// Los textos de la revisión previa, como cadenas, para que la pantalla y el PDF digan lo mismo.

extension RevisionPreITV.Resultado {
    var titulo: String {
        switch self {
        case .probablementeNoPasa: String(localized: "Así es probable que no pase")
        case .hayRiesgo: String(localized: "Hay cosas que conviene arreglar antes")
        case .incompleta: String(localized: "Falta por revisar")
        case .sinProblemasVistos: String(localized: "No vemos nada en contra en lo revisado")
        }
    }

    var icono: String {
        switch self {
        case .probablementeNoPasa: "xmark.octagon.fill"
        case .hayRiesgo: "exclamationmark.triangle.fill"
        case .incompleta: "questionmark.circle.fill"
        case .sinProblemasVistos: "checkmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .probablementeNoPasa: .red
        case .hayRiesgo: .orange
        case .incompleta: .secondary
        case .sinProblemasVistos: .green
        }
    }
}

extension GravedadITV {
    var nombre: String {
        switch self {
        case .leve: String(localized: "defecto leve")
        case .grave: String(localized: "defecto grave")
        case .muyGrave: String(localized: "defecto muy grave")
        }
    }
}

extension HallazgoITV {
    var titulo: String {
        switch motivo {
        case .punto(let punto): punto.defecto
        case .testigoMotor: String(localized: "El testigo del motor está encendido.")
        case .codigosGuardados(let codigos): String(localized: "Hay códigos guardados: \(codigos.textos).")
        case .codigosPendientes(let codigos): String(localized: "Hay fallos pendientes de confirmar: \(codigos.textos).")
        case .codigosPermanentes(let codigos): String(localized: "Hay códigos permanentes: \(codigos.textos).")
        case .monitoresSinCompletar(let monitores):
            String(localized: "Autodiagnósticos sin completar: \(monitores.map(\.nombreEnTexto).formatted(.list(type: .and))).")
        case .borradoReciente: String(localized: "Los códigos se han borrado hace muy poco.")
        }
    }

    /// De dónde sale: la norma y su apartado, o que es un aviso propio.
    var origen: String {
        if let gravedad, let apartado {
            String(localized: "RD 920/2017, anexo I, \(apartado): \(gravedad.nombre).")
        } else {
            String(localized: "Aviso de Obdoctor, no es un apartado de la norma.")
        }
    }
}

extension [CodigoAveria] {
    var textos: String {
        map(\.texto).formatted(.list(type: .and))
    }
}

extension Monitor {
    /// El mismo nombre que en pantalla, como cadena para los informes.
    var nombreEnTexto: String {
        switch self {
        case .fallosEncendido: String(localized: "Fallos de encendido")
        case .sistemaCombustible: String(localized: "Sistema de combustible")
        case .componentes: String(localized: "Componentes")
        case .catalizador: String(localized: "Catalizador")
        case .catalizadorCalefactado: String(localized: "Catalizador calefactado")
        case .evaporacion: String(localized: "Sistema de evaporación")
        case .aireSecundario: String(localized: "Aire secundario")
        case .sondaLambda: String(localized: "Sondas lambda")
        case .calentadorSondaLambda: String(localized: "Calentador de las sondas lambda")
        case .catalizadorNMHC: String(localized: "Catalizador de hidrocarburos")
        case .nox: String(localized: "Reducción de NOx")
        case .presionSobrealimentacion: String(localized: "Presión del turbo")
        case .sensorGasesEscape: String(localized: "Sensor de gases de escape")
        case .filtroParticulas: String(localized: "Filtro de partículas")
        case .egr: String(localized: "EGR y distribución variable")
        }
    }
}

extension FuenteITV {
    var texto: String {
        let partes = consolidado.split(separator: "-")
        let fecha = partes.reversed().joined(separator: "/")
        return String(localized: "Reglas: \(norma), texto consolidado del \(fecha). La estación aplica además su manual. Obdoctor informa, no certifica.")
    }
}
