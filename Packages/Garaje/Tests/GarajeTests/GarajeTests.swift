import Conocimiento
import Foundation
import Garaje
import ObdNucleo
import Testing

private let calendario: Calendar = {
    var calendario = Calendar(identifier: .gregorian)
    calendario.timeZone = TimeZone(identifier: "Europe/Madrid")!
    return calendario
}()

private func fecha(_ anyo: Int, _ mes: Int, _ dia: Int, hora: Int = 0) -> Date {
    calendario.date(from: DateComponents(year: anyo, month: mes, day: dia, hour: hora))!
}

@Suite("Garaje")
struct GarajeTests {
    @Test func elPlanGratisAdmiteUnCoche() throws {
        var garaje = Garaje()
        try garaje.anadir(Coche(nombre: "  Ibiza  "), limite: Garaje.cochesGratis)
        #expect(garaje.activo?.nombre == "Ibiza")
        #expect(throws: ErrorGaraje.lleno) { try garaje.anadir(Coche(nombre: "Clio"), limite: Garaje.cochesGratis) }
        try garaje.anadir(Coche(nombre: "Clio"), limite: Garaje.cochesPro)
        #expect(garaje.activo?.nombre == "Clio")
    }

    @Test func noAdmiteNombresVacios() {
        var garaje = Garaje()
        #expect(throws: ErrorGaraje.nombreVacio) { try garaje.anadir(Coche(nombre: "   "), limite: 1) }
    }

    @Test func alBorrarElActivoPasaAOtro() throws {
        var garaje = Garaje()
        try garaje.anadir(Coche(nombre: "A"), limite: 5)
        try garaje.anadir(Coche(nombre: "B"), limite: 5)
        garaje.eliminar(try #require(garaje.activo).id)
        #expect(garaje.activo?.nombre == "A")
        garaje.eliminar(try #require(garaje.activo).id)
        #expect(garaje.activo == nil)
    }

    @Test func encuentraElCochePorElBastidorAunqueSeEscribaConEspacios() throws {
        var garaje = Garaje()
        try garaje.anadir(Coche(nombre: "A", vin: "vsszzz5f zdem00001"), limite: 1)
        let vin = try #require(VIN("VSSZZZ5FZDEM00001"))
        #expect(garaje.coche(vin: vin)?.nombre == "A")
    }

    @Test func elHistorialVaDelMasRecienteAlMasAntiguoYTieneTope() throws {
        var garaje = Garaje()
        try garaje.anadir(Coche(nombre: "A"), limite: 1)
        let id = try #require(garaje.activo).id
        for dia in 0..<(Garaje.maximoEscaneos + 5) {
            let escaneo = EscaneoGuardado(fecha: fecha(2026, 1, 1).addingTimeInterval(Double(dia) * 86_400))
            try garaje.guardar(escaneo, en: id)
        }
        let escaneos = try #require(garaje.coche(id)).escaneos
        #expect(escaneos.count == Garaje.maximoEscaneos)
        #expect(escaneos[0].fecha > escaneos[1].fecha)
    }

    @Test func diceCuandoSalioAntesUnCodigo() {
        let marzo = EscaneoGuardado(fecha: fecha(2026, 3, 1), almacenados: ["P0420"])
        let junio = EscaneoGuardado(fecha: fecha(2026, 6, 1), pendientes: ["P0420", "P0171"])
        let coche = Coche(nombre: "A", escaneos: [junio, marzo])
        #expect(coche.vezAnterior("P0420", excluyendo: junio.id) == fecha(2026, 3, 1))
        #expect(coche.vezAnterior("P0171", excluyendo: junio.id) == nil)
        #expect(coche.vezAnterior("P0420") == fecha(2026, 6, 1))
    }

    @Test func laFechaDeLaTarjetaMandaSobreLaCalculada() throws {
        let hoy = fecha(2026, 1, 1)
        var coche = Coche(nombre: "A", matriculacion: fecha(2015, 3, 10))
        let estimada = try #require(coche.proximaITV(hoy: hoy, calendario: calendario))
        #expect(estimada.estimada)
        #expect(estimada.fecha == fecha(2026, 3, 10))
        coche.itvCaduca = fecha(2025, 12, 1)
        let tarjeta = try #require(coche.proximaITV(hoy: hoy, calendario: calendario))
        #expect(!tarjeta.estimada)
        #expect(tarjeta.fecha == fecha(2025, 12, 1))
        #expect(Coche(nombre: "B").proximaITV(hoy: hoy, calendario: calendario) == nil)
    }
}

@Suite("Plan de avisos")
struct PlanAvisosTests {
    private func garaje() throws -> Garaje {
        var garaje = Garaje()
        let recordatorios = [
            Recordatorio(tipo: .seguro, fecha: fecha(2026, 2, 1)),
            Recordatorio(tipo: .aceite, kilometros: 120_000),
            Recordatorio(tipo: .impuesto, fecha: fecha(2025, 1, 1)),
        ]
        try garaje.anadir(Coche(nombre: "A", itvCaduca: fecha(2026, 4, 15), recordatorios: recordatorios), limite: 1)
        return garaje
    }

    @Test func gratisSoloAvisaDeLaITVUnaSemanaAntes() throws {
        let avisos = PlanAvisos.avisos(garaje: try garaje(), hoy: fecha(2026, 1, 1), pro: false, calendario: calendario)
        #expect(avisos.map(\.cuando) == [fecha(2026, 4, 8, hora: PlanAvisos.hora)])
    }

    @Test func proAvisaUnMesAntesYConLosRecordatoriosFuturos() throws {
        let avisos = PlanAvisos.avisos(garaje: try garaje(), hoy: fecha(2026, 1, 1), pro: true, calendario: calendario)
        #expect(avisos.map(\.cuando) == [
            fecha(2026, 2, 1, hora: PlanAvisos.hora),
            fecha(2026, 3, 16, hora: PlanAvisos.hora),
            fecha(2026, 4, 8, hora: PlanAvisos.hora),
        ])
        #expect(Set(avisos.map(\.id)).count == avisos.count)
    }

    @Test func noProgramaNadaEnElPasado() throws {
        let avisos = PlanAvisos.avisos(garaje: try garaje(), hoy: fecha(2026, 4, 8, hora: 11), pro: true, calendario: calendario)
        #expect(avisos.isEmpty)
    }
}

@Suite("Almacén del garaje")
struct AlmacenGarajeTests {
    private func carpeta() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("garaje-\(UUID().uuidString)")
    }

    @Test func sinArchivoElGarajeEmpiezaVacio() throws {
        let almacen = AlmacenGaraje(archivo: carpeta().appendingPathComponent("garaje.json"))
        #expect(try almacen.cargar() == Garaje())
    }

    @Test func loGuardadoSeVuelveALeer() throws {
        let base = carpeta()
        defer { try? FileManager.default.removeItem(at: base) }
        let almacen = AlmacenGaraje(archivo: base.appendingPathComponent("garaje.json"))
        var garaje = Garaje()
        try garaje.anadir(
            Coche(
                nombre: "A",
                categoria: .furgoneta,
                combustible: .diesel,
                matriculacion: fecha(2018, 1, 1),
                escaneos: [EscaneoGuardado(fecha: fecha(2026, 1, 1), almacenados: ["P0420"], testigo: true)],
                recordatorios: [Recordatorio(tipo: .otro, nota: "Ruedas", kilometros: 90_000)]
            ),
            limite: 1
        )
        try almacen.guardar(garaje)
        #expect(try almacen.cargar() == garaje)
    }

    @Test func unArchivoDanadoSeApartaYNoSePierde() throws {
        let base = carpeta()
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let archivo = base.appendingPathComponent("garaje.json")
        try Data("no es json".utf8).write(to: archivo)
        let almacen = AlmacenGaraje(archivo: archivo)
        #expect(throws: ErrorAlmacen.danado) { try almacen.cargar() }
        #expect(!FileManager.default.fileExists(atPath: archivo.path))
        let apartados = try FileManager.default.contentsOfDirectory(atPath: base.path)
        #expect(apartados.count == 1 && apartados[0].hasPrefix("garaje-danado-"))
        #expect(try almacen.cargar() == Garaje())
    }
}

@Suite("Borrado de datos")
struct BorradoTests {
    @Test func borraTambienLosArchivosApartados() throws {
        let carpeta = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: carpeta) }
        try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        let archivo = carpeta.appendingPathComponent("garaje.json")
        try Data("no es un garaje".utf8).write(to: archivo)
        let almacen = AlmacenGaraje(archivo: archivo)
        #expect(throws: ErrorAlmacen.danado) { try almacen.cargar() }
        #expect(try FileManager.default.contentsOfDirectory(atPath: carpeta.path).count == 1)
        almacen.borrarApartados()
        #expect(try FileManager.default.contentsOfDirectory(atPath: carpeta.path).isEmpty)
    }
}
