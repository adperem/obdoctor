import Foundation
import ObdNucleo

/// Calificación de un defecto en la ITV (RD 920/2017, artículo 11).
public enum GravedadITV: String, Codable, Sendable, CaseIterable, Comparable {
    case leve
    case grave
    case muyGrave = "muy_grave"

    public static func < (a: GravedadITV, b: GravedadITV) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }
}

/// Algo que se puede comprobar sin herramientas, con el apartado de la norma del que sale.
public struct PuntoInspeccion: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let grupo: String
    /// En positivo: la respuesta buena es "sí".
    public let pregunta: String
    /// Lo que apuntaría la estación si la respuesta es "no".
    public let defecto: String
    public let gravedad: GravedadITV
    public let apartado: String
}

/// De qué texto de la norma salen las reglas. Se enseña junto al resultado.
public struct FuenteITV: Codable, Sendable, Equatable {
    public let norma: String
    /// Fecha del texto consolidado, AAAA-MM-DD.
    public let consolidado: String
    public let documento: String
}

public enum RespuestaPunto: String, Codable, Sendable {
    case bien
    case mal
}

/// Las respuestas de la revisión visual de un coche. Caducan: lo que estaba bien hace meses puede no estarlo.
public struct RevisionVisualGuardada: Codable, Sendable, Equatable {
    public static let diasDeValidez = 30

    public var coche: UUID?
    public var fecha: Date
    public var respuestas: [String: RespuestaPunto]

    public init(coche: UUID?, fecha: Date, respuestas: [String: RespuestaPunto]) {
        self.coche = coche
        self.fecha = fecha
        self.respuestas = respuestas
    }

    /// Las respuestas si son de ese coche y siguen vigentes. Si no, ninguna.
    public func vigentes(coche: UUID?, hoy: Date) -> [String: RespuestaPunto] {
        let edad = hoy.timeIntervalSince(fecha)
        guard coche == self.coche, edad < Double(Self.diasDeValidez) * 86_400 else { return [:] }
        return respuestas
    }
}

/// Lo que el asistente no contesta con el modelo: eso lo dice la ficha.
public enum PreguntaAsistente {
    private static let raices = [
        "conduc", "conduz", "circul", "grave", "peligr", "urgen", "puedo seguir", "sigo", "puedo ir",
        "viaj", "arriesg", "coger el coche", "usar el coche", "ir asi",
    ]

    /// Si pregunta por la gravedad o por si se puede seguir conduciendo.
    public static func pideVeredicto(_ texto: String) -> Bool {
        let llano = texto.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es_ES"))
        return raices.contains { llano.contains($0) }
    }
}

/// Algo que ha encontrado la pre-ITV.
public struct HallazgoITV: Sendable, Equatable {
    public enum Motivo: Sendable, Equatable {
        /// Un punto de la revisión visual contestado con "no".
        case punto(PuntoInspeccion)
        /// El testigo del motor está encendido.
        case testigoMotor
        /// Hay códigos guardados con el testigo apagado.
        case codigosGuardados([CodigoAveria])
        case codigosPendientes([CodigoAveria])
        case codigosPermanentes([CodigoAveria])
        case monitoresSinCompletar([Monitor])
        case borradoReciente(kilometros: Int?, minutos: Int?)
    }

    public let motivo: Motivo
    /// Nil en los avisos de Obdoctor, que no son un defecto de la norma.
    public let gravedad: GravedadITV?
    public let apartado: String?
}

public struct RevisionPreITV: Sendable, Equatable {
    public enum Resultado: Sendable, Equatable {
        /// Algo de lo visto es un defecto grave o muy grave.
        case probablementeNoPasa
        /// Defectos leves o avisos.
        case hayRiesgo
        /// Nada en contra, pero falta leer el coche o contestar preguntas.
        case incompleta
        /// Nada en contra en lo revisado. No es un "pasa": la estación mira mucho más.
        case sinProblemasVistos
    }

    public let resultado: Resultado
    /// Los más graves primero.
    public let hallazgos: [HallazgoITV]
    public let puntosSinContestar: Int
    public let cocheLeido: Bool
}

/// Reglas de la revisión previa a la ITV. Los puntos visuales y su gravedad salen de `itv-es.json`.
public struct ReglasITV: Sendable {
    public let fuente: FuenteITV
    public let puntos: [PuntoInspeccion]

    /// Apartado con el que la norma permite valorar las emisiones por lectura del diagnóstico a bordo.
    public static let apartadoDiagnosticoChispa = "8.2.1.2 d"
    public static let apartadoDiagnosticoCompresion = "8.2.2.2"

    /// Umbrales propios, no de la norma, para avisar de un borrado reciente.
    static let kilometrosBorradoReciente = 100
    static let minutosBorradoReciente = 180

    public static func cargar() throws(ErrorConocimiento) -> ReglasITV {
        guard let url = Bundle.module.url(forResource: "itv-es", withExtension: "json"),
              let datos = try? Data(contentsOf: url)
        else { throw ErrorConocimiento.recursoAusente("itv-es") }
        return try ReglasITV(datos: datos)
    }

    public init(datos: Data) throws(ErrorConocimiento) {
        let archivo: Archivo
        do {
            archivo = try JSONDecoder().decode(Archivo.self, from: datos)
        } catch {
            throw ErrorConocimiento.datosNoValidos("reglas de la ITV")
        }
        guard archivo.version == 1 else { throw ErrorConocimiento.datosNoValidos("versión de las reglas de la ITV") }
        guard Set(archivo.puntos.map(\.id)).count == archivo.puntos.count,
              archivo.puntos.allSatisfy({ !$0.apartado.isEmpty })
        else { throw ErrorConocimiento.datosNoValidos("puntos de la ITV") }
        fuente = archivo.fuente
        puntos = archivo.puntos
    }

    /// - Parameters:
    ///   - lectura: la del adaptador, o nil si no se ha leído el coche.
    ///   - respuestas: por `id` de punto. Los puntos sin respuesta no cuentan como buenos.
    public func revisar(lectura: ResultadoEscaneo?, respuestas: [String: RespuestaPunto]) -> RevisionPreITV {
        var hallazgos: [HallazgoITV] = []
        if let lectura {
            hallazgos = hallazgosDelCoche(lectura)
        }
        for punto in puntos where respuestas[punto.id] == .mal {
            hallazgos.append(HallazgoITV(motivo: .punto(punto), gravedad: punto.gravedad, apartado: punto.apartado))
        }
        // Orden estable: los más graves primero y, a igualdad, como se han ido encontrando.
        let ordenados = hallazgos.enumerated().sorted { a, b in
            let ga = Self.peso(a.element.gravedad)
            let gb = Self.peso(b.element.gravedad)
            return ga == gb ? a.offset < b.offset : ga > gb
        }.map(\.element)

        let sinContestar = puntos.count(where: { respuestas[$0.id] == nil })
        let resultado: RevisionPreITV.Resultado
        if ordenados.contains(where: { ($0.gravedad ?? .leve) >= .grave }) {
            resultado = .probablementeNoPasa
        } else if !ordenados.isEmpty {
            resultado = .hayRiesgo
        } else if lectura?.estado == nil || sinContestar > 0 {
            resultado = .incompleta
        } else {
            resultado = .sinProblemasVistos
        }
        return RevisionPreITV(
            resultado: resultado,
            hallazgos: ordenados,
            puntosSinContestar: sinContestar,
            cocheLeido: lectura != nil
        )
    }

    private static func peso(_ gravedad: GravedadITV?) -> Int {
        switch gravedad {
        case .muyGrave: 3
        case .grave: 2
        case .leve: 1
        case nil: 0
        }
    }

    private func hallazgosDelCoche(_ lectura: ResultadoEscaneo) -> [HallazgoITV] {
        var hallazgos: [HallazgoITV] = []
        let testigo = lectura.estado?.testigoEncendido == true
        if testigo {
            let apartado = lectura.estado?.encendido == .compresion
                ? Self.apartadoDiagnosticoCompresion
                : Self.apartadoDiagnosticoChispa
            hallazgos.append(HallazgoITV(motivo: .testigoMotor, gravedad: .grave, apartado: apartado))
        }

        let guardados = Self.sinRepetir(lectura.almacenados)
        if !testigo, !guardados.isEmpty {
            hallazgos.append(HallazgoITV(motivo: .codigosGuardados(guardados), gravedad: nil, apartado: nil))
        }
        let pendientes = Self.sinRepetir(lectura.pendientes)
        if !pendientes.isEmpty {
            hallazgos.append(HallazgoITV(motivo: .codigosPendientes(pendientes), gravedad: nil, apartado: nil))
        }
        let permanentes = Self.sinRepetir(lectura.permanentes ?? [])
        if !testigo, !permanentes.isEmpty {
            hallazgos.append(HallazgoITV(motivo: .codigosPermanentes(permanentes), gravedad: nil, apartado: nil))
        }
        if let sinCompletar = lectura.estado?.pendientes, !sinCompletar.isEmpty {
            hallazgos.append(HallazgoITV(motivo: .monitoresSinCompletar(sinCompletar), gravedad: nil, apartado: nil))
        }

        let pocosKilometros = lectura.kilometrosDesdeBorrado.map { $0 < Self.kilometrosBorradoReciente } ?? false
        let pocosMinutos = lectura.minutosDesdeBorrado.map { $0 < Self.minutosBorradoReciente } ?? false
        if pocosKilometros || pocosMinutos {
            hallazgos.append(HallazgoITV(
                motivo: .borradoReciente(kilometros: lectura.kilometrosDesdeBorrado, minutos: lectura.minutosDesdeBorrado),
                gravedad: nil,
                apartado: nil
            ))
        }
        return hallazgos
    }

    private static func sinRepetir(_ grupos: [CodigosDeECU]) -> [CodigoAveria] {
        Set(grupos.flatMap(\.codigos)).sorted()
    }

    private struct Archivo: Decodable {
        let version: Int
        let fuente: FuenteITV
        let puntos: [PuntoInspeccion]
    }
}
