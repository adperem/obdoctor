import Conocimiento
import Foundation
import ObdNucleo
import Testing

@Suite("Datos incluidos en la app")
struct DatosIncluidosTests {
    let base: BaseConocimiento

    init() throws {
        base = try BaseConocimiento.cargar()
    }

    @Test func cargaOBDexDelCommitFijado() {
        #expect(base.numeroCodigos == 9533)
        #expect(base.origen.commit == "9ba1ffa095f3140d9e21b985b322ddea3134bb60")
        #expect(base.origen.licencia == "CC0-1.0")
        #expect(base.origen.atribucion == "Datos de códigos OBD-II: obdex (CC0-1.0)")
    }

    @Test func losCodigosDeLosCochesDeDemostracionTienenFicha() throws {
        for texto in ["P0420", "P2002", "P2463", "P0171"] {
            let codigo = try #require(CodigoAveria(texto: texto))
            let explicacion = base.explicacion(de: codigo)
            #expect(explicacion.ficha != nil, "\(texto) sin ficha")
            #expect(explicacion.obdex != nil)
            #expect(explicacion.sistema == .motor)
        }
    }

    @Test func ningunaFichaSinRevisarDaVeredicto() {
        #expect(base.numeroFichas > 0)
        for texto in ["P0016", "P0101", "P0128", "P0420", "P0442", "P2463"] {
            let explicacion = base.explicacion(de: texto)
            if explicacion.nivel != .revisada {
                #expect(explicacion.veredicto == nil, "\(texto) da veredicto sin revisar")
            }
        }
        #expect(base.numeroFichasRevisadas <= base.numeroFichas)
    }

    @Test func elCatalizadorTieneVeredictoRevisado() {
        let explicacion = base.explicacion(de: "P0420")
        #expect(explicacion.nivel == .revisada)
        #expect(explicacion.veredicto == Veredicto(gravedad: .media, conduccion: .conPrecaucion))
    }

    /// Fuga de combustible (riesgo de incendio), motor sobrecalentado y presión de aceite baja.
    @Test(arguments: ["P0093", "P0217", "P0524"])
    func loMasPeligrosoDicePararYa(codigo: String) {
        #expect(base.explicacion(de: codigo).veredicto == Veredicto(gravedad: .critica, conduccion: .paraYa))
    }

    @Test func ningunVeredictoDiceSeguirConGravedadAlta() {
        for texto in ["P0016", "P0101", "P0128", "P0171", "P0172", "P0174", "P0299", "P0300", "P0301",
                      "P0335", "P0401", "P0420", "P0430", "P0442", "P0455", "P2002", "P2463"] {
            guard let veredicto = base.explicacion(de: texto).veredicto else { continue }
            if veredicto.conduccion == .puedesSeguir {
                #expect(veredicto.gravedad == .baja, "\(texto)")
            }
        }
    }

    @Test func unCodigoGenericoSinFichaEsBasico() {
        // Un código de airbag que no está previsto que tenga ficha.
        let explicacion = base.explicacion(de: "B0003")
        #expect(explicacion.nivel == .basica)
        #expect(explicacion.obdex?.tituloIngles.isEmpty == false)
        #expect(explicacion.ficha == nil)
        #expect(explicacion.veredicto == nil)
        #expect(explicacion.tituloAutomatico?.isEmpty == false)
    }

    @Test func todoCodigoSinFichaTieneTituloAutomatico() {
        #expect(base.numeroTitulosAutomaticos == base.numeroCodigos - base.numeroFichas)
    }

    @Test func conFichaNoSeUsaElTituloAutomatico() {
        #expect(base.explicacion(de: "P0420").tituloAutomatico == nil)
    }

    @Test func unCodigoDeFabricanteEsDesconocido() {
        let explicacion = base.explicacion(de: "P1234")
        #expect(explicacion.nivel == .desconocida)
        #expect(explicacion.veredicto == nil)
        #expect(explicacion.sistema == .motor)
    }

    @Test func daIgualMayusculasQueMinusculas() {
        #expect(base.explicacion(de: "p0420") == base.explicacion(de: "P0420"))
    }

    @Test func clasificaPorSistema() {
        #expect(base.explicacion(de: "C0035").sistema == .chasis)
        #expect(base.explicacion(de: "B0001").sistema == .carroceria)
        #expect(base.explicacion(de: "U0100").sistema == .red)
    }
}

@Suite("Revisión de las fichas")
struct RevisionFichasTests {
    static let commit = "9ba1ffa095f3140d9e21b985b322ddea3134bb60"

    static func obdex(huella: String = "463ee1096e5a1f67") -> Data {
        Data("""
        {"origen":{"proyecto":"OBDex","repositorio":"r","commit":"\(commit)","licencia":"CC0-1.0","atribucion":"a"},
         "codigos":[{"codigo":"P0420","categoria":"powertrain","titulo_en":"Catalyst","huella":"\(huella)"}]}
        """.utf8)
    }

    static func fichas(revision: String, huella: String = "463ee1096e5a1f67", conduccion: String = "puedes_seguir") -> Data {
        Data("""
        {"version":1,"fichas":[{"codigo":"P0420","titulo":"t","resumen":"r","gravedad":"baja","conduccion":"\(conduccion)",
          "causas":["c"],"que_revisar":["q"],"para_el_taller":"p","revision":\(revision),
          "origen":{"commit":"\(commit)","huella":"\(huella)"}}]}
        """.utf8)
    }

    @Test func revisadaYConElOrigenIntactoDaVeredicto() throws {
        let base = try BaseConocimiento(
            datosOBDex: Self.obdex(),
            datosFichas: Self.fichas(revision: #"{"por":"Adrian","fecha":"2026-12-10"}"#)
        )
        let explicacion = base.explicacion(de: "P0420")
        #expect(explicacion.nivel == .revisada)
        #expect(explicacion.veredicto == Veredicto(gravedad: .baja, conduccion: .puedesSeguir))
    }

    @Test func sinRevisionNoHayVeredicto() throws {
        let base = try BaseConocimiento(datosOBDex: Self.obdex(), datosFichas: Self.fichas(revision: "null"))
        #expect(base.explicacion(de: "P0420").nivel == .borrador)
        #expect(base.explicacion(de: "P0420").veredicto == nil)
    }

    @Test(arguments: [
        #"{"por":"","fecha":"2026-12-10"}"#,
        #"{"por":"  ","fecha":"2026-12-10"}"#,
        #"{"por":"Adrian","fecha":"ayer"}"#,
    ])
    func unaRevisionIncompletaNoCuenta(revision: String) throws {
        let base = try BaseConocimiento(datosOBDex: Self.obdex(), datosFichas: Self.fichas(revision: revision))
        #expect(base.explicacion(de: "P0420").veredicto == nil)
    }

    @Test func siCambiaElTextoDeOrigenLaRevisionDejaDeValer() throws {
        let base = try BaseConocimiento(
            datosOBDex: Self.obdex(huella: "0000000000000000"),
            datosFichas: Self.fichas(revision: #"{"por":"Adrian","fecha":"2026-12-10"}"#)
        )
        #expect(base.explicacion(de: "P0420").nivel == .borrador)
        #expect(base.explicacion(de: "P0420").veredicto == nil)
    }

    static func titulos(commit: String = Self.commit, version: Int = 1, titulo: String = "Catalizador: fallo") -> Data {
        Data(#"{"version":\#(version),"commit":"\#(commit)","titulos":{"P0430":"\#(titulo)"}}"#.utf8)
    }

    static let obdexSinFicha = Data("""
    {"origen":{"proyecto":"OBDex","repositorio":"r","commit":"\(commit)","licencia":"CC0-1.0","atribucion":"a"},
     "codigos":[{"codigo":"P0430","categoria":"powertrain","titulo_en":"Catalyst","huella":"h"}]}
    """.utf8)

    @Test func elTituloAutomaticoNoDaVeredicto() throws {
        let base = try BaseConocimiento(
            datosOBDex: Self.obdexSinFicha,
            datosFichas: Self.fichas(revision: "null"),
            datosTitulos: Self.titulos()
        )
        let explicacion = base.explicacion(de: "P0430")
        #expect(explicacion.nivel == .basica)
        #expect(explicacion.tituloAutomatico == "Catalizador: fallo")
        #expect(explicacion.veredicto == nil)
    }

    @Test func losTitulosDeOtroCommitOVaciosNoSeUsan() throws {
        for datos in [Self.titulos(commit: "otro"), Self.titulos(titulo: "")] {
            let base = try BaseConocimiento(
                datosOBDex: Self.obdexSinFicha,
                datosFichas: Self.fichas(revision: "null"),
                datosTitulos: datos
            )
            #expect(base.explicacion(de: "P0430").tituloAutomatico == nil)
            #expect(base.explicacion(de: "P0430").obdex?.tituloIngles == "Catalyst")
        }
    }

    @Test func rechazaTitulosMalFormados() {
        for datos in [Data("{}".utf8), Self.titulos(version: 2)] {
            #expect(throws: ErrorConocimiento.self) {
                try BaseConocimiento(
                    datosOBDex: Self.obdexSinFicha,
                    datosFichas: Self.fichas(revision: "null"),
                    datosTitulos: datos
                )
            }
        }
    }

    @Test func rechazaDatosMalFormados() {
        #expect(throws: ErrorConocimiento.self) {
            try BaseConocimiento(datosOBDex: Data("{}".utf8), datosFichas: Self.fichas(revision: "null"))
        }
        #expect(throws: ErrorConocimiento.self) {
            try BaseConocimiento(datosOBDex: Self.obdex(), datosFichas: Self.fichas(revision: "null", conduccion: "a_tope"))
        }
    }

    @Test func rechazaCodigosNoValidos() {
        let malo = Data("""
        {"origen":{"proyecto":"OBDex","repositorio":"r","commit":"c","licencia":"CC0-1.0","atribucion":"a"},
         "codigos":[{"codigo":"X9999","categoria":"powertrain","titulo_en":"t","huella":"h"}]}
        """.utf8)
        #expect(throws: ErrorConocimiento.self) {
            try BaseConocimiento(datosOBDex: malo, datosFichas: Self.fichas(revision: "null"))
        }
    }
}
