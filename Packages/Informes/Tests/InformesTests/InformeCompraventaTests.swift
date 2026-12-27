import Conocimiento
import Informes
import ObdNucleo
import SimuladorELM
import Testing

@Suite("Informe de compraventa")
struct InformeCompraventaTests {
    let conocimiento: BaseConocimiento
    let puntos: [PuntoInspeccion]

    init() throws {
        conocimiento = try BaseConocimiento.cargar()
        puntos = try ReglasITV.cargar().puntos
    }

    private func leer(_ coche: CocheSimulado) async throws -> ResultadoEscaneo {
        let escaner = Escaner(canal: CanalSimulado(coche: coche))
        _ = try await escaner.conectar()
        return try await escaner.escanear()
    }

    private func informe(_ lectura: ResultadoEscaneo, _ datos: DatosCompraventa) -> InformeCompraventa {
        InformeCompraventa(lectura: lectura, datos: datos, conocimiento: conocimiento, puntos: puntos)
    }

    private var todoBien: [String: RespuestaPunto] {
        Dictionary(uniqueKeysWithValues: puntos.map { ($0.id, RespuestaPunto.bien) })
    }

    @Test func unBastidorDistintoEsUnaAlerta() async throws {
        let lectura = try await leer(.gasolinaConP0420)
        let resultado = informe(lectura, DatosCompraventa(vinDocumentos: "VF1AAAAAAAAAAAAAA"))
        #expect(resultado.senales.contains {
            $0.nivel == .alerta && $0.asunto == .vinDistinto(centralita: "VSSZZZ5FZDEM00001", documentos: "VF1AAAAAAAAAAAAAA")
        })
    }

    @Test func elBastidorSeComparaSinEspaciosNiMayusculas() async throws {
        let lectura = try await leer(.gasolinaConP0420)
        let resultado = informe(lectura, DatosCompraventa(vinDocumentos: "vsszzz5f zdem-00001"))
        #expect(resultado.senales.contains { $0.asunto == .vinCoincide("VSSZZZ5FZDEM00001") })
    }

    @Test func elTestigoEncendidoEsUnaAlertaYVaPrimero() async throws {
        let lectura = try await leer(.gasolinaConP0420)
        let resultado = informe(lectura, DatosCompraventa(respuestas: todoBien))
        #expect(resultado.numeroAlertas >= 1)
        #expect(resultado.senales.first?.nivel == .alerta)
        let niveles = resultado.senales.map(\.nivel)
        #expect(niveles == niveles.sorted(by: >))
    }

    @Test func unCochedeSinPreguntasContestadasNoCuentaComoBien() async throws {
        let lectura = try await leer(.gasolinaConP0420)
        let resultado = informe(lectura, DatosCompraventa())
        #expect(resultado.senales.contains {
            $0.nivel == .sinDato && $0.asunto == .revisionVisual(fallos: [], sinContestar: puntos.count)
        })
    }

    @Test(arguments: [
        (100_000.0, 60_000, Senal.Nivel.alerta),
        (100_000.0, 100_200, Senal.Nivel.correcto),
        (100_000.0, 130_000, Senal.Nivel.atencion),
    ])
    func comparaLosKilometros(centralita: Double, cuadro: Int, nivel: Senal.Nivel) async throws {
        var coche = CocheSimulado.gasolinaConP0420
        let valor = UInt32(centralita * 10)
        coche.centralitas[0].pids[0xA6] = [
            UInt8(truncatingIfNeeded: valor >> 24), UInt8(truncatingIfNeeded: valor >> 16),
            UInt8(truncatingIfNeeded: valor >> 8), UInt8(truncatingIfNeeded: valor),
        ]
        let lectura = try await leer(coche)
        let resultado = informe(lectura, DatosCompraventa(kilometrosCuadro: cuadro))
        #expect(resultado.senales.contains {
            $0.nivel == nivel && $0.asunto == .kilometros(centralita: Int(centralita), cuadro: cuadro)
        })
    }

    @Test func unBorradoDeHaceNadaEsUnaAlerta() async throws {
        var coche = CocheSimulado.gasolinaConP0420
        coche.centralitas[0].pids[0x31] = [0x00, 0x05]
        let lectura = try await leer(coche)
        let resultado = informe(lectura, DatosCompraventa())
        #expect(resultado.senales.contains {
            if case .borrado(let kilometros, _) = $0.asunto { return $0.nivel == .alerta && kilometros == 5 }
            return false
        })
    }
}
