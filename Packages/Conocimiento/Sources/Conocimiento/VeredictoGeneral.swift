import ObdNucleo

/// La respuesta a "¿puedo seguir conduciendo?" para el coche entero, a partir de todos sus códigos.
///
/// Sale solo de fichas revisadas y de dos reglas fijas que únicamente pueden endurecerla:
/// - Con un código sin ficha revisada nunca se dice que se puede conducir, ni siquiera con cuidado.
/// - Con fallos de encendido y el testigo parpadeando hay que parar: el combustible sin quemar daña el
///   catalizador. El OBD no distingue fijo de parpadeo, así que lo dice el usuario.
public struct VeredictoGeneral: Sendable, Equatable {
    public enum Respuesta: Sendable, Equatable {
        /// Ningún código y el testigo apagado. No es un "puedes conducir": el OBD no lo ve todo.
        case sinAverias
        /// El coche dice que hay una avería, pero no ha dado ningún código.
        case averiaSinCodigo
        /// Ningún código, y el coche tampoco dice cómo está el testigo.
        case sinDatos
        /// Lo más grave de las fichas revisadas.
        case segunFichas(Veredicto)
        /// Hay códigos sin ficha revisada y los demás no obligan a ir al taller. Trae lo que dicen los demás.
        case sinValorar(conocido: Veredicto?)
        /// Fallos de encendido con el testigo parpadeando.
        case testigoParpadeando
    }

    public let respuesta: Respuesta
    /// Los códigos con la respuesta más estricta: los que explican el veredicto.
    public let codigosDecisivos: [CodigoAveria]
    /// Los que no tienen ficha revisada.
    public let codigosSinValorar: [CodigoAveria]
    /// Hay que preguntar si el testigo parpadea.
    public let hayFallosDeEncendido: Bool

    /// Nil si no se puede dar un veredicto.
    public var veredicto: Veredicto? {
        switch respuesta {
        case .segunFichas(let veredicto): veredicto
        case .testigoParpadeando: Veredicto(gravedad: .critica, conduccion: .paraYa)
        case .sinAverias, .averiaSinCodigo, .sinDatos, .sinValorar: nil
        }
    }
}

extension BaseConocimiento {
    /// Veredicto de una lectura completa: cuentan los códigos guardados, los pendientes y los permanentes.
    public func veredictoGeneral(de resultado: ResultadoEscaneo, testigoParpadea: Bool? = nil) -> VeredictoGeneral {
        veredictoGeneral(
            codigos: resultado.codigosPresentes,
            testigoEncendido: resultado.estado?.testigoEncendido,
            codigosAnunciados: resultado.estado?.numeroCodigos ?? 0,
            testigoParpadea: testigoParpadea
        )
    }

    /// - Parameters:
    ///   - testigoEncendido: nil si el coche no lo dice.
    ///   - codigosAnunciados: cuántos códigos dice tener la centralita (PID 01), los haya dado o no.
    ///   - testigoParpadea: lo que ha contestado el usuario. Solo cuenta con fallos de encendido.
    public func veredictoGeneral(
        codigos: [CodigoAveria],
        testigoEncendido: Bool?,
        codigosAnunciados: Int = 0,
        testigoParpadea: Bool? = nil
    ) -> VeredictoGeneral {
        let unicos = Set(codigos).sorted()
        var valorados: [(codigo: CodigoAveria, veredicto: Veredicto)] = []
        var sinValorar: [CodigoAveria] = []
        for codigo in unicos {
            if let veredicto = explicacion(de: codigo).veredicto {
                valorados.append((codigo, veredicto))
            } else {
                sinValorar.append(codigo)
            }
        }
        let fallosDeEncendido = unicos.filter(\.esFalloDeEncendido)

        var peor: Veredicto?
        if let gravedad = valorados.map({ $0.veredicto.gravedad }).max(),
           let conduccion = valorados.map({ $0.veredicto.conduccion }).max() {
            peor = Veredicto(gravedad: gravedad, conduccion: conduccion)
        }
        var decisivos = valorados.filter { $0.veredicto.conduccion == peor?.conduccion }.map { $0.codigo }

        let respuesta: VeredictoGeneral.Respuesta
        if testigoParpadea == true, !fallosDeEncendido.isEmpty {
            respuesta = .testigoParpadeando
            decisivos = fallosDeEncendido
        } else if unicos.isEmpty {
            if testigoEncendido == true || codigosAnunciados > 0 {
                respuesta = .averiaSinCodigo
            } else {
                respuesta = testigoEncendido == nil ? .sinDatos : .sinAverias
            }
        } else if let peor, sinValorar.isEmpty || peor.conduccion >= .soloAlTaller {
            respuesta = .segunFichas(peor)
        } else {
            respuesta = .sinValorar(conocido: peor)
        }
        return VeredictoGeneral(
            respuesta: respuesta,
            codigosDecisivos: decisivos,
            codigosSinValorar: sinValorar,
            hayFallosDeEncendido: !fallosDeEncendido.isEmpty
        )
    }
}

extension CodigoAveria {
    /// Fallos de encendido ("misfire"), también los de vehículos de combustible alternativo.
    /// Un test comprueba que son exactamente los que OBDex describe así.
    public var esFalloDeEncendido: Bool { Self.fallosDeEncendido.contains(texto) }

    private static let fallosDeEncendido: Set<String> = [
        "P0300", "P0301", "P0302", "P0303", "P0304", "P0305", "P0306", "P0307", "P0308", "P0309",
        "P0310", "P0311", "P0312", "P0313", "P0314", "P0316", "P0363",
        "P2E58", "P2E59", "P2E5A", "P2E5B", "P2E5C", "P2E5D", "P2E5E", "P2E5F", "P2E60", "P2E61",
    ]
}
