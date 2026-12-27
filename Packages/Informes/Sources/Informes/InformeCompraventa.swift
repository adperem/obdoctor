import Conocimiento
import ObdNucleo

/// Lo que se sabe del coche usado además de la lectura.
public struct DatosCompraventa: Sendable, Equatable {
    /// El bastidor del permiso de circulación o de la ficha técnica, tal como se ha escrito.
    public var vinDocumentos: String
    /// Los kilómetros que marca el cuadro.
    public var kilometrosCuadro: Int?
    /// Tensión en el conector al conectar.
    public var tensionBateria: Double?
    public var respuestas: [String: RespuestaPunto]

    public init(
        vinDocumentos: String = "",
        kilometrosCuadro: Int? = nil,
        tensionBateria: Double? = nil,
        respuestas: [String: RespuestaPunto] = [:]
    ) {
        self.vinDocumentos = vinDocumentos
        self.kilometrosCuadro = kilometrosCuadro
        self.tensionBateria = tensionBateria
        self.respuestas = respuestas
    }
}

/// Una cosa que el informe dice del coche.
public struct Senal: Sendable, Equatable {
    public enum Nivel: Int, Sendable, Comparable {
        case correcto
        case sinDato
        case atencion
        case alerta

        public static func < (a: Nivel, b: Nivel) -> Bool { a.rawValue < b.rawValue }
    }

    public enum Asunto: Sendable, Equatable {
        case vinCoincide(String)
        case vinDistinto(centralita: String, documentos: String)
        /// Falta uno de los dos para comparar.
        case vinSinComparar(centralita: String?)
        case testigo(encendido: Bool?)
        case sinCodigos
        case codigos(guardados: [CodigoAveria], pendientes: [CodigoAveria], permanentes: [CodigoAveria])
        case borrado(kilometros: Int?, minutos: Int?)
        case monitores(sinCompletar: [Monitor], total: Int)
        case recorridoConTestigo(kilometros: Int)
        case kilometros(centralita: Int?, cuadro: Int?)
        case bateria(voltios: Double?)
        case revisionVisual(fallos: [PuntoInspeccion], sinContestar: Int)
    }

    public let nivel: Nivel
    public let asunto: Asunto
}

public struct InformeCompraventa: Sendable, Equatable {
    /// Los más preocupantes primero.
    public let senales: [Senal]

    public var numeroAlertas: Int { senales.count { $0.nivel == .alerta } }
    public var numeroAvisos: Int { senales.count { $0.nivel == .atencion } }
    public var numeroSinDato: Int { senales.count { $0.nivel == .sinDato } }

    // Umbrales propios para decir que el borrado de códigos es reciente.
    static let kilometrosBorradoMuyReciente = 100
    static let minutosBorradoMuyReciente = 180
    static let kilometrosBorradoReciente = 1000

    public init(
        lectura: ResultadoEscaneo,
        datos: DatosCompraventa,
        conocimiento: BaseConocimiento,
        puntos: [PuntoInspeccion]
    ) {
        var senales: [Senal] = []
        senales.append(Self.bastidor(lectura.vin, datos.vinDocumentos))

        if let testigo = lectura.estado?.testigoEncendido {
            senales.append(Senal(nivel: testigo ? .alerta : .correcto, asunto: .testigo(encendido: testigo)))
        } else {
            senales.append(Senal(nivel: .sinDato, asunto: .testigo(encendido: nil)))
        }

        senales.append(Self.codigos(lectura, conocimiento))
        senales.append(Self.borrado(lectura))

        if let estado = lectura.estado, !estado.monitores.isEmpty {
            let pendientes = estado.pendientes
            senales.append(Senal(
                nivel: pendientes.isEmpty ? .correcto : .atencion,
                asunto: .monitores(sinCompletar: pendientes, total: estado.monitores.count)
            ))
        }

        if let km = lectura.kilometrosConTestigo, km > 0 {
            senales.append(Senal(nivel: .atencion, asunto: .recorridoConTestigo(kilometros: km)))
        }

        senales.append(Self.kilometros(lectura.odometro, datos.kilometrosCuadro))

        if let tension = datos.tensionBateria {
            let baja = Bateria.valorar(reposo: tension)
            let nivel: Senal.Nivel = baja == .baja || baja == .descargada ? .atencion : .correcto
            senales.append(Senal(nivel: nivel, asunto: .bateria(voltios: tension)))
        } else {
            senales.append(Senal(nivel: .sinDato, asunto: .bateria(voltios: nil)))
        }

        let fallos = puntos.filter { datos.respuestas[$0.id] == .mal }
        let sinContestar = puntos.count { datos.respuestas[$0.id] == nil }
        let nivelVisual: Senal.Nivel = if fallos.contains(where: { $0.gravedad >= .grave }) {
            .alerta
        } else if !fallos.isEmpty {
            .atencion
        } else if sinContestar > 0 {
            .sinDato
        } else {
            .correcto
        }
        senales.append(Senal(nivel: nivelVisual, asunto: .revisionVisual(fallos: fallos, sinContestar: sinContestar)))

        self.senales = senales.enumerated().sorted { a, b in
            a.element.nivel == b.element.nivel ? a.offset < b.offset : a.element.nivel > b.element.nivel
        }.map(\.element)
    }

    private static func bastidor(_ centralita: VIN?, _ escrito: String) -> Senal {
        let documentos = escrito.uppercased().filter { $0.isLetter || $0.isNumber }
        guard let centralita else {
            return Senal(nivel: .sinDato, asunto: .vinSinComparar(centralita: nil))
        }
        if documentos.isEmpty {
            return Senal(nivel: .sinDato, asunto: .vinSinComparar(centralita: centralita.valor))
        }
        if documentos == centralita.valor {
            return Senal(nivel: .correcto, asunto: .vinCoincide(centralita.valor))
        }
        return Senal(nivel: .alerta, asunto: .vinDistinto(centralita: centralita.valor, documentos: documentos))
    }

    private static func codigos(_ lectura: ResultadoEscaneo, _ conocimiento: BaseConocimiento) -> Senal {
        func unicos(_ grupos: [CodigosDeECU]) -> [CodigoAveria] {
            Set(grupos.flatMap(\.codigos)).sorted()
        }
        let guardados = unicos(lectura.almacenados)
        let pendientes = unicos(lectura.pendientes)
        let permanentes = unicos(lectura.permanentes ?? [])
        guard !(guardados.isEmpty && pendientes.isEmpty && permanentes.isEmpty) else {
            return Senal(nivel: .correcto, asunto: .sinCodigos)
        }
        // Alerta si alguno obliga a ir al taller o no tiene ficha revisada.
        let preocupante = lectura.codigosPresentes.contains { codigo in
            guard let veredicto = conocimiento.explicacion(de: codigo).veredicto else { return true }
            return veredicto.conduccion >= .soloAlTaller
        }
        return Senal(
            nivel: preocupante ? .alerta : .atencion,
            asunto: .codigos(guardados: guardados, pendientes: pendientes, permanentes: permanentes)
        )
    }

    private static func borrado(_ lectura: ResultadoEscaneo) -> Senal {
        let km = lectura.kilometrosDesdeBorrado
        let minutos = lectura.minutosDesdeBorrado
        let asunto = Senal.Asunto.borrado(kilometros: km, minutos: minutos)
        guard km != nil || minutos != nil else { return Senal(nivel: .sinDato, asunto: asunto) }
        let muyReciente = (km.map { $0 < kilometrosBorradoMuyReciente } ?? false)
            || (minutos.map { $0 < minutosBorradoMuyReciente } ?? false)
        if muyReciente { return Senal(nivel: .alerta, asunto: asunto) }
        let reciente = km.map { $0 < kilometrosBorradoReciente } ?? false
        return Senal(nivel: reciente ? .atencion : .correcto, asunto: asunto)
    }

    private static func kilometros(_ centralita: Double?, _ cuadro: Int?) -> Senal {
        guard let centralita else {
            return Senal(nivel: .sinDato, asunto: .kilometros(centralita: nil, cuadro: cuadro))
        }
        let leidos = Int(centralita.rounded())
        let asunto = Senal.Asunto.kilometros(centralita: leidos, cuadro: cuadro)
        guard let cuadro else { return Senal(nivel: .sinDato, asunto: asunto) }
        let margen = max(500, leidos / 100)
        // El cuadro marcando menos que la centralita es la señal de un cuentakilómetros tocado.
        if cuadro < leidos - margen { return Senal(nivel: .alerta, asunto: asunto) }
        if cuadro > leidos + margen { return Senal(nivel: .atencion, asunto: asunto) }
        return Senal(nivel: .correcto, asunto: asunto)
    }
}
