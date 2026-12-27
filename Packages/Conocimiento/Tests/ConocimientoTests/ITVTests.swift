import Conocimiento
import Foundation
// Con @testable para construir lecturas a medida: sus inicializadores no son públicos.
@testable import ObdNucleo
import Testing

private let calendario: Calendar = {
    var calendario = Calendar(identifier: .gregorian)
    calendario.timeZone = TimeZone(identifier: "Europe/Madrid")!
    return calendario
}()

private func fecha(_ anyo: Int, _ mes: Int, _ dia: Int) -> Date {
    calendario.date(from: DateComponents(year: anyo, month: mes, day: dia))!
}

@Suite("Calendario de la ITV")
struct CalendarioITVTests {
    private func proxima(_ categoria: CategoriaVehiculo, matriculado: Date, hoy: Date) -> Date? {
        CalendarioITV.proximaInspeccion(categoria, matriculacion: matriculado, hoy: hoy, calendario: calendario)
    }

    /// RD 920/2017, 6.1: exento hasta 4 años, bienal hasta los 10 y anual después.
    @Test func turismo() {
        let matriculado = fecha(2015, 3, 10)
        #expect(proxima(.turismo, matriculado: matriculado, hoy: fecha(2016, 1, 1)) == fecha(2019, 3, 10))
        #expect(proxima(.turismo, matriculado: matriculado, hoy: fecha(2019, 3, 10)) == fecha(2019, 3, 10))
        #expect(proxima(.turismo, matriculado: matriculado, hoy: fecha(2019, 3, 11)) == fecha(2021, 3, 10))
        #expect(proxima(.turismo, matriculado: matriculado, hoy: fecha(2024, 1, 1)) == fecha(2025, 3, 10))
        #expect(proxima(.turismo, matriculado: matriculado, hoy: fecha(2025, 3, 11)) == fecha(2026, 3, 10))
        #expect(proxima(.turismo, matriculado: matriculado, hoy: fecha(2026, 3, 11)) == fecha(2027, 3, 10))
    }

    /// Exenta hasta 2 años, bienal hasta 6, anual hasta 10 y semestral después.
    @Test func furgoneta() {
        let matriculada = fecha(2010, 1, 15)
        #expect(proxima(.furgoneta, matriculado: matriculada, hoy: fecha(2010, 6, 1)) == fecha(2012, 1, 15))
        #expect(proxima(.furgoneta, matriculado: matriculada, hoy: fecha(2014, 2, 1)) == fecha(2016, 1, 15))
        #expect(proxima(.furgoneta, matriculado: matriculada, hoy: fecha(2016, 2, 1)) == fecha(2017, 1, 15))
        #expect(proxima(.furgoneta, matriculado: matriculada, hoy: fecha(2020, 2, 1)) == fecha(2020, 7, 15))
        #expect(proxima(.furgoneta, matriculado: matriculada, hoy: fecha(2020, 8, 1)) == fecha(2021, 1, 15))
    }

    @Test func motocicleta() {
        let matriculada = fecha(2012, 5, 1)
        #expect(proxima(.motocicleta, matriculado: matriculada, hoy: fecha(2024, 6, 1)) == fecha(2026, 5, 1))
    }

    @Test func unaFechaAbsurdaNoCuelga() {
        #expect(proxima(.furgoneta, matriculado: fecha(1800, 1, 1), hoy: fecha(2026, 1, 1)) == nil)
    }
}

@Suite("Revisión previa a la ITV")
struct PreITVTests {
    let reglas: ReglasITV

    init() throws {
        reglas = try ReglasITV.cargar()
    }

    private func codigo(_ texto: String) -> CodigoAveria { CodigoAveria(texto: texto)! }

    private func lectura(
        testigo: Bool = false,
        encendido: TipoEncendido = .chispa,
        monitores: [EstadoMonitor] = [],
        almacenados: [String] = [],
        pendientes: [String] = [],
        kilometrosDesdeBorrado: Int? = 5000,
        conEstado: Bool = true
    ) -> ResultadoEscaneo {
        ResultadoEscaneo(
            protocolo: .can11bits500k,
            pidsAdmitidos: [],
            estado: conEstado
                ? EstadoDiagnostico(testigoEncendido: testigo, numeroCodigos: almacenados.count, encendido: encendido, monitores: monitores)
                : nil,
            almacenados: [CodigosDeECU(ecu: "7E8", codigos: almacenados.map(codigo))],
            pendientes: [CodigosDeECU(ecu: "7E8", codigos: pendientes.map(codigo))],
            permanentes: nil,
            congelados: nil,
            vin: nil,
            kilometrosDesdeBorrado: kilometrosDesdeBorrado,
            minutosDesdeBorrado: nil,
            kilometrosConTestigo: nil,
            minutosConTestigo: nil,
            tensionModulo: nil,
            odometro: nil
        )
    }

    private var todoBien: [String: RespuestaPunto] {
        Dictionary(uniqueKeysWithValues: reglas.puntos.map { ($0.id, RespuestaPunto.bien) })
    }

    @Test func citaLaNormaYSuVersion() {
        #expect(reglas.fuente.documento == "BOE-A-2017-12841")
        #expect(reglas.fuente.consolidado == "2024-09-18")
        #expect(reglas.puntos.allSatisfy { !$0.apartado.isEmpty && !$0.pregunta.isEmpty && !$0.defecto.isEmpty })
    }

    @Test func conTodoBienNoDicePasaSinoSinProblemasVistos() {
        let revision = reglas.revisar(lectura: lectura(), respuestas: todoBien)
        #expect(revision.resultado == .sinProblemasVistos)
        #expect(revision.hallazgos.isEmpty)
        #expect(revision.puntosSinContestar == 0)
    }

    @Test func sinLeerElCocheOSinContestarEstaIncompleta() {
        #expect(reglas.revisar(lectura: nil, respuestas: todoBien).resultado == .incompleta)
        #expect(reglas.revisar(lectura: lectura(), respuestas: [:]).resultado == .incompleta)
        #expect(reglas.revisar(lectura: lectura(conEstado: false), respuestas: todoBien).resultado == .incompleta)
    }

    @Test(arguments: [
        (TipoEncendido.chispa, ReglasITV.apartadoDiagnosticoChispa),
        (TipoEncendido.compresion, ReglasITV.apartadoDiagnosticoCompresion),
    ])
    func conElTestigoEncendidoProbablementeNoPasa(encendido: TipoEncendido, apartado: String) {
        let revision = reglas.revisar(
            lectura: lectura(testigo: true, encendido: encendido, almacenados: ["P0420"]),
            respuestas: todoBien
        )
        #expect(revision.resultado == .probablementeNoPasa)
        #expect(revision.hallazgos.first?.motivo == .testigoMotor)
        #expect(revision.hallazgos.first?.apartado == apartado)
    }

    @Test func unDefectoLeveEsRiesgoYUnoGraveNoPasa() {
        var respuestas = todoBien
        respuestas["escobillas"] = .mal
        #expect(reglas.revisar(lectura: lectura(), respuestas: respuestas).resultado == .hayRiesgo)

        respuestas["claxon"] = .mal
        let revision = reglas.revisar(lectura: lectura(), respuestas: respuestas)
        #expect(revision.resultado == .probablementeNoPasa)
        #expect(revision.hallazgos.first?.gravedad == .grave)
        #expect(revision.hallazgos.first?.apartado == "7.7 a")
    }

    /// Los avisos propios no llevan gravedad ni apartado: no son defectos de la norma.
    @Test func losMonitoresYElBorradoSonAvisosPropios() {
        let revision = reglas.revisar(
            lectura: lectura(
                monitores: [EstadoMonitor(monitor: .catalizador, completado: false)],
                pendientes: ["P0171"],
                kilometrosDesdeBorrado: 3
            ),
            respuestas: todoBien
        )
        #expect(revision.resultado == .hayRiesgo)
        #expect(revision.hallazgos.count == 3)
        #expect(revision.hallazgos.allSatisfy { $0.gravedad == nil && $0.apartado == nil })
    }

    @Test func rechazaDatosQueNoEntiende() {
        #expect(throws: ErrorConocimiento.self) { try ReglasITV(datos: Data("{}".utf8)) }
    }
}

@Suite("Batería")
struct BateriaTests {
    @Test func valoraElReposo() {
        #expect(Bateria.valorar(reposo: 12.6) == .cargada)
        #expect(Bateria.valorar(reposo: 12.3) == .aMedias)
        #expect(Bateria.valorar(reposo: 12.1) == .baja)
        #expect(Bateria.valorar(reposo: 11.8) == .descargada)
    }

    @Test func siNoCaeLaTensionNoSeHaVistoElArranque() {
        #expect(Bateria.valorar(arranque: 12.4, reposo: 12.6) == .noCaptado)
        #expect(Bateria.valorar(arranque: 10.4, reposo: 12.6) == .bien)
        #expect(Bateria.valorar(arranque: 8.9, reposo: 12.6) == .justa)
    }

    @Test func conclusiones() {
        #expect(Bateria.conclusion(reposo: nil, minimoArranque: nil, cargando: nil) == .incompleta)
        #expect(Bateria.conclusion(reposo: 12.6, minimoArranque: 10.4, cargando: 14.2) == .bien)
        #expect(Bateria.conclusion(reposo: 12.6, minimoArranque: nil, cargando: 14.2) == .incompleta)
        #expect(Bateria.conclusion(reposo: 12.3, minimoArranque: 10.4, cargando: 14.2) == .cargarYRepetir)
        #expect(Bateria.conclusion(reposo: 12.6, minimoArranque: 8.5, cargando: 14.2) == .revisarBateria)
        #expect(Bateria.conclusion(reposo: 11.6, minimoArranque: nil, cargando: nil) == .revisarBateria)
        #expect(Bateria.conclusion(reposo: 12.3, minimoArranque: 10.4, cargando: 12.6) == .revisarAlternador)
        #expect(Bateria.conclusion(reposo: 12.7, minimoArranque: 10.4, cargando: 15.6) == .revisarAlternador)
    }
}

@Suite("Respuestas guardadas y preguntas al asistente")
struct RevisionGuardadaTests {
    @Test func lasRespuestasSonDeUnCocheYCaducan() {
        let coche = UUID()
        let guardada = RevisionVisualGuardada(coche: coche, fecha: fecha(2026, 1, 1), respuestas: ["claxon": .bien])
        #expect(guardada.vigentes(coche: coche, hoy: fecha(2026, 1, 20)) == ["claxon": .bien])
        #expect(guardada.vigentes(coche: UUID(), hoy: fecha(2026, 1, 20)).isEmpty)
        #expect(guardada.vigentes(coche: coche, hoy: fecha(2026, 3, 1)).isEmpty)
    }

    @Test(arguments: [
        "¿Puedo seguir conduciendo?", "¿Es grave?", "¿Puedo circular así?", "¿Es PELIGROSO?",
        "¿Puedo ir a Madrid?", "Mañana salgo de viaje", "¿Me arriesgo si cojo el coche?",
    ])
    func elVeredictoNoSeLePreguntaAlModelo(pregunta: String) {
        #expect(PreguntaAsistente.pideVeredicto(pregunta))
    }

    @Test(arguments: ["¿Qué es el catalizador?", "¿Cuánto puede costar?", "¿Qué le digo al taller?"])
    func lasDemasSi(pregunta: String) {
        #expect(!PreguntaAsistente.pideVeredicto(pregunta))
    }
}
