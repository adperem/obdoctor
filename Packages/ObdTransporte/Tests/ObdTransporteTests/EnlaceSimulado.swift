import ObdNucleo
import ObdTransporte
import SimuladorELM

/// Enlace serie de prueba: pasa cada escritura al simulador de ELM327 y devuelve la respuesta en trozos,
/// como llegaría por notificaciones Bluetooth LE.
actor EnlaceSimulado: EnlaceSerie {
    private var simulador: SimuladorELM327
    private let salida: AsyncStream<[UInt8]>.Continuation
    private let tamanoTrozo: Int
    /// Si es true, la respuesta llega después de que `escribir` vuelva; si no, durante la escritura.
    private let diferido: Bool

    var responde = true
    private var enVuelo = false
    /// Escrituras que llegaron antes del prompt de la anterior. Debe quedarse en 0.
    private(set) var solapes = 0
    private(set) var escrituras: [String] = []

    init(coche: CocheSimulado, tamanoTrozo: Int, diferido: Bool, salida: AsyncStream<[UInt8]>.Continuation) {
        simulador = SimuladorELM327(coche: coche)
        self.tamanoTrozo = tamanoTrozo
        self.diferido = diferido
        self.salida = salida
    }

    static func crear(
        coche: CocheSimulado = .gasolinaConP0420,
        tamanoTrozo: Int = 20,
        diferido: Bool = true
    ) -> (CanalSerie, EnlaceSimulado) {
        let (flujo, continuacion) = AsyncStream.makeStream(of: [UInt8].self)
        let enlace = EnlaceSimulado(coche: coche, tamanoTrozo: tamanoTrozo, diferido: diferido, salida: continuacion)
        return (CanalSerie(enlace: enlace, entrada: flujo), enlace)
    }

    func dejarDeResponder() { responde = false }
    func volverAResponder() { responde = true }

    /// Simula que el adaptador se apaga o se pierde la conexión.
    func cortar() { salida.finish() }

    /// Bytes que el adaptador manda sin que se le pida nada.
    func emitir(_ texto: String) { salida.yield(Array(texto.utf8)) }

    func escribir(_ bytes: [UInt8]) async throws(ErrorCanal) {
        let texto = String(decoding: bytes, as: UTF8.self)
        escrituras.append(texto)
        if enVuelo { solapes += 1 }
        guard responde else { return }
        let respuesta = simulador.procesar(texto)
        let trozos = Troceador.trozos(Array(respuesta.utf8), maximo: tamanoTrozo)
        enVuelo = true
        if diferido {
            Task {
                for trozo in trozos {
                    await Task.yield()
                    self.entregar(trozo)
                }
                self.terminarVuelo()
            }
        } else {
            trozos.forEach { salida.yield($0) }
            enVuelo = false
        }
    }

    private func entregar(_ trozo: [UInt8]) { salida.yield(trozo) }
    private func terminarVuelo() { enVuelo = false }
}
