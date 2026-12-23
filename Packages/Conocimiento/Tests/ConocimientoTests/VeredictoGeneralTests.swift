import Conocimiento
import ObdNucleo
import Testing

@Suite("Veredicto general")
struct VeredictoGeneralTests {
    let base: BaseConocimiento

    init() throws {
        base = try BaseConocimiento.cargar()
    }

    private func codigos(_ textos: String...) throws -> [CodigoAveria] {
        try textos.map { try #require(CodigoAveria(texto: $0)) }
    }

    @Test func mandaLaFichaMasEstricta() throws {
        // P0420: con precaución. P0300: solo al taller.
        let general = base.veredictoGeneral(codigos: try codigos("P0420", "P0300"), testigoEncendido: true)
        #expect(general.respuesta == .segunFichas(Veredicto(gravedad: .alta, conduccion: .soloAlTaller)))
        #expect(general.codigosDecisivos.map(\.texto) == ["P0300"])
        #expect(general.codigosSinValorar.isEmpty)
    }

    @Test func unSoloCodigoDaElVeredictoDeSuFicha() throws {
        let general = base.veredictoGeneral(codigos: try codigos("P0420"), testigoEncendido: true)
        #expect(general.veredicto == base.explicacion(de: "P0420").veredicto)
        #expect(!general.hayFallosDeEncendido)
    }

    /// B0003 no tiene ficha y P1234 es del fabricante.
    @Test(arguments: ["B0003", "P1234"])
    func conUnCodigoSinFichaNuncaDiceQueSePuedeConducir(sinFicha: String) throws {
        let general = base.veredictoGeneral(codigos: try codigos("P0420", sinFicha), testigoEncendido: true)
        #expect(general.respuesta == .sinValorar(conocido: Veredicto(gravedad: .media, conduccion: .conPrecaucion)))
        #expect(general.veredicto == nil)
        #expect(general.codigosSinValorar.map(\.texto) == [sinFicha])

        let solo = base.veredictoGeneral(codigos: try codigos(sinFicha), testigoEncendido: false)
        #expect(solo.respuesta == .sinValorar(conocido: nil))
        #expect(solo.veredicto == nil)
    }

    /// Un código sin ficha no puede tapar otro que obliga a parar o a ir al taller.
    @Test func unCodigoSinFichaNoQuitaElAvisoGrave() throws {
        let parar = base.veredictoGeneral(codigos: try codigos("B0003", "P0217"), testigoEncendido: true)
        #expect(parar.veredicto?.conduccion == .paraYa)
        #expect(parar.codigosSinValorar.map(\.texto) == ["B0003"])
        let taller = base.veredictoGeneral(codigos: try codigos("B0003", "P0300"), testigoEncendido: true)
        #expect(taller.veredicto?.conduccion == .soloAlTaller)
    }

    @Test func sinCodigos() {
        #expect(base.veredictoGeneral(codigos: [], testigoEncendido: false).respuesta == .sinAverias)
        #expect(base.veredictoGeneral(codigos: [], testigoEncendido: true).respuesta == .averiaSinCodigo)
        #expect(base.veredictoGeneral(codigos: [], testigoEncendido: false, codigosAnunciados: 2).respuesta == .averiaSinCodigo)
        #expect(base.veredictoGeneral(codigos: [], testigoEncendido: nil).respuesta == .sinDatos)
        #expect(base.veredictoGeneral(codigos: [], testigoEncendido: false).veredicto == nil)
    }

    // MARK: - Testigo parpadeando

    /// P0307 no tiene ficha: la regla del parpadeo vale igual.
    @Test(arguments: ["P0300", "P0307"])
    func conFallosDeEncendidoYParpadeoHayQueParar(codigo: String) throws {
        let general = base.veredictoGeneral(
            codigos: try codigos("P0420", codigo),
            testigoEncendido: true,
            testigoParpadea: true
        )
        #expect(general.respuesta == .testigoParpadeando)
        #expect(general.veredicto == Veredicto(gravedad: .critica, conduccion: .paraYa))
        #expect(general.codigosDecisivos.map(\.texto) == [codigo])
        #expect(general.hayFallosDeEncendido)
    }

    @Test func decirQueNoParpadeaNoSuavizaElVeredicto() throws {
        let lista = try codigos("P0300")
        let sinResponder = base.veredictoGeneral(codigos: lista, testigoEncendido: true)
        let fijo = base.veredictoGeneral(codigos: lista, testigoEncendido: true, testigoParpadea: false)
        #expect(fijo == sinResponder)
        #expect(fijo.veredicto?.conduccion == .soloAlTaller)
    }

    @Test func sinFallosDeEncendidoElParpadeoNoCuenta() throws {
        let general = base.veredictoGeneral(codigos: try codigos("P0420"), testigoEncendido: true, testigoParpadea: true)
        #expect(general.veredicto?.conduccion == .conPrecaucion)
    }

    /// La lista del código, frente a todos los códigos P que OBDex describe como "misfire".
    @Test func losFallosDeEncendidoSonLosDeOBDex() {
        var descritos: Set<String> = []
        var marcados: Set<String> = []
        for alto in UInt8(0x00)...0x3F {
            for bajo in UInt8.min...UInt8.max {
                guard let codigo = CodigoAveria(alto, bajo) else { continue }
                if codigo.esFalloDeEncendido { marcados.insert(codigo.texto) }
                if base.explicacion(de: codigo).obdex?.tituloIngles.lowercased().contains("misfire") == true {
                    descritos.insert(codigo.texto)
                }
            }
        }
        #expect(!descritos.isEmpty)
        #expect(marcados == descritos)
    }
}
