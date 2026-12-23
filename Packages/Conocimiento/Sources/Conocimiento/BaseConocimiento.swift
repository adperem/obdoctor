import Foundation
import ObdNucleo

public enum ErrorConocimiento: Error, Equatable, Sendable {
    case recursoAusente(String)
    case datosNoValidos(String)
}

/// Lo que la app sabe de un código.
public struct Explicacion: Sendable, Equatable {
    public enum Nivel: Sendable, Equatable {
        /// Ficha en español revisada a mano: muestra gravedad y "¿puedo conducir?".
        case revisada
        /// Ficha en español sin revisar, o revisada sobre un texto de origen que ha cambiado.
        case borrador
        /// Sin ficha: el título de OBDex en inglés y su traducción automática sin revisar.
        case basica
        /// No es un código genérico: lo define el fabricante.
        case desconocida
    }

    public let codigo: String
    public let nivel: Nivel
    public let ficha: FichaCodigo?
    public let obdex: CodigoOBDex?
    public let sistema: Sistema?
    /// Título en español generado con el glosario, sin revisar. Solo en códigos sin ficha.
    /// Hay que enseñarlo siempre marcado como traducción automática.
    public let tituloAutomatico: String?

    /// Solo existe en fichas revisadas. Ni las fichas sin revisar ni OBDex ni el modelo de IA dan veredicto.
    public var veredicto: Veredicto? {
        guard nivel == .revisada, let ficha else { return nil }
        return Veredicto(gravedad: ficha.gravedad, conduccion: ficha.conduccion)
    }
}

/// Códigos de OBDex y fichas en español, cargados del propio paquete. Nada se descarga.
public struct BaseConocimiento: Sendable {
    public let origen: OrigenOBDex
    private let codigos: [String: CodigoOBDex]
    private let fichas: [String: FichaCodigo]
    private let titulos: [String: String]

    public var numeroCodigos: Int { codigos.count }
    public var numeroFichas: Int { fichas.count }
    public var numeroTitulosAutomaticos: Int { titulos.count }
    public var numeroFichasRevisadas: Int { fichas.keys.count(where: { explicacion(de: $0).nivel == .revisada }) }

    /// Carga los datos incluidos en la app. Tarda unas décimas: llamar fuera del hilo principal.
    public static func cargar() throws(ErrorConocimiento) -> BaseConocimiento {
        try BaseConocimiento(
            datosOBDex: recurso("obdex"),
            datosFichas: recurso("fichas-es"),
            datosTitulos: recurso("titulos-es")
        )
    }

    /// Sin `datosTitulos`, los códigos sin ficha se quedan solo con el título en inglés.
    public init(datosOBDex: Data, datosFichas: Data, datosTitulos: Data? = nil) throws(ErrorConocimiento) {
        let decodificador = JSONDecoder()
        let obdex: ArchivoOBDex
        let archivoFichas: ArchivoFichas
        let archivoTitulos: ArchivoTitulos?
        do {
            obdex = try decodificador.decode(ArchivoOBDex.self, from: datosOBDex)
            archivoFichas = try decodificador.decode(ArchivoFichas.self, from: datosFichas)
            archivoTitulos = try datosTitulos.map { try decodificador.decode(ArchivoTitulos.self, from: $0) }
        } catch {
            throw ErrorConocimiento.datosNoValidos("JSON")
        }
        guard archivoFichas.version == 1 else { throw ErrorConocimiento.datosNoValidos("versión de las fichas") }

        var codigos: [String: CodigoOBDex] = [:]
        for codigo in obdex.codigos {
            guard CodigoAveria(texto: codigo.codigo) != nil, codigos[codigo.codigo] == nil else {
                throw ErrorConocimiento.datosNoValidos("código \(codigo.codigo)")
            }
            codigos[codigo.codigo] = codigo
        }
        var fichas: [String: FichaCodigo] = [:]
        for ficha in archivoFichas.fichas {
            guard CodigoAveria(texto: ficha.codigo) != nil, fichas[ficha.codigo] == nil else {
                throw ErrorConocimiento.datosNoValidos("ficha \(ficha.codigo)")
            }
            fichas[ficha.codigo] = ficha
        }
        var titulos: [String: String] = [:]
        if let archivoTitulos {
            guard archivoTitulos.version == 1 else { throw ErrorConocimiento.datosNoValidos("versión de los títulos") }
            // Traducidos de otro commit de OBDex pueden no corresponder a estos códigos: no se usan.
            if archivoTitulos.commit == obdex.origen.commit {
                titulos = archivoTitulos.titulos.filter { !$0.value.isEmpty }
            }
        }
        self.origen = obdex.origen
        self.codigos = codigos
        self.fichas = fichas
        self.titulos = titulos
    }

    public func explicacion(de codigo: CodigoAveria) -> Explicacion {
        explicacion(de: codigo.texto)
    }

    public func explicacion(de texto: String) -> Explicacion {
        let codigo = texto.uppercased()
        let obdex = codigos[codigo]
        let ficha = fichas[codigo]
        let nivel: Explicacion.Nivel
        if let ficha {
            // Una revisión solo vale para el texto de origen que se revisó.
            let origenIntacto = ficha.origen.commit == origen.commit && ficha.origen.huella == obdex?.huella
            nivel = ficha.tieneRevision && origenIntacto ? .revisada : .borrador
        } else if obdex != nil {
            nivel = .basica
        } else {
            nivel = .desconocida
        }
        return Explicacion(
            codigo: codigo,
            nivel: nivel,
            ficha: ficha,
            obdex: obdex,
            sistema: Sistema(codigo: codigo),
            tituloAutomatico: nivel == .basica ? titulos[codigo] : nil
        )
    }

    private static func recurso(_ nombre: String) throws(ErrorConocimiento) -> Data {
        guard let url = Bundle.module.url(forResource: nombre, withExtension: "json") else {
            throw ErrorConocimiento.recursoAusente(nombre)
        }
        do {
            return try Data(contentsOf: url)
        } catch {
            throw ErrorConocimiento.recursoAusente(nombre)
        }
    }
}

private struct ArchivoOBDex: Decodable {
    let origen: OrigenOBDex
    let codigos: [CodigoOBDex]
}

private struct ArchivoTitulos: Decodable {
    let version: Int
    let commit: String
    let titulos: [String: String]
}

private struct ArchivoFichas: Decodable {
    let version: Int
    let fichas: [FichaCodigo]
}
