import ObdNucleo

/// Lo único que cada transporte (Bluetooth LE o Wi-Fi) tiene que ofrecer: escribir bytes hacia el adaptador.
/// Los bytes que llegan se entregan por el `AsyncStream` que se pasa al crear el `CanalSerie`; cuando el
/// transporte se desconecta, termina ese flujo.
public protocol EnlaceSerie: Sendable {
    func escribir(_ bytes: [UInt8]) async throws(ErrorCanal)
    /// Libera el transporte (cierra el socket). Por defecto no hace nada: en Bluetooth LE la conexión la
    /// cierra `CentralBLE.desconectar()`.
    func cerrar() async
}

extension EnlaceSerie {
    public func cerrar() async {}
}

/// Canal hacia un ELM327 real sobre cualquier enlace serie.
///
/// - Una sola petición en vuelo: no se escribe un comando hasta que el anterior ha devuelto el prompt `>`
///   o ha vencido su tiempo. Un carácter recibido mientras el ELM327 trabaja interrumpe la operación.
/// - Cada respuesta se junta con `AcumuladorRespuesta`, acotada, hasta el prompt.
/// - Si el enlace termina, la petición en curso y todas las siguientes fallan con `.desconectado`.
public actor CanalSerie: CanalELM {
    private let enlace: any EnlaceSerie
    private let entrada: AsyncStream<[UInt8]>
    private var escucha: Task<Void, Never>?
    private var acumulador: AcumuladorRespuesta

    private var ocupado = false
    private var turnos: [CheckedContinuation<Void, Never>] = []

    private var siguienteId: UInt64 = 0
    private var espera: (id: UInt64, continuacion: CheckedContinuation<Result<String, ErrorCanal>, Never>)?
    private var temporizador: Task<Void, Never>?
    /// Respuesta completa que llegó antes de empezar a esperarla (por ejemplo, durante la escritura).
    private var respuestaAdelantada: Result<String, ErrorCanal>?
    private var cerrado = false

    public init(enlace: any EnlaceSerie, entrada: AsyncStream<[UInt8]>, limite: Int = RespuestaELM.longitudMaxima) {
        self.enlace = enlace
        self.entrada = entrada
        self.acumulador = AcumuladorRespuesta(limite: limite)
    }

    deinit {
        escucha?.cancel()
        temporizador?.cancel()
    }

    public var estaCerrado: Bool { cerrado }

    public func enviar(_ comando: ComandoAutorizado, tiempoMaximo: Duration) async throws(ErrorCanal) -> String {
        escuchar()
        await tomarTurno()
        defer { soltarTurno() }
        guard !cerrado else { throw ErrorCanal.desconectado }

        // Lo que quede de una respuesta anterior (vencida o tardía) no es de este comando.
        acumulador.vaciar()
        respuestaAdelantada = nil
        try await enlace.escribir(Array((comando.texto + "\r").utf8))
        return try await esperarRespuesta(tiempoMaximo).get()
    }

    /// Cierra el canal y el transporte: el usuario desconecta o la app pasa a segundo plano por Wi-Fi.
    /// También se llama solo cuando el transporte termina el flujo de entrada.
    public func cerrar() async {
        guard !cerrado else { return }
        cerrado = true
        escucha?.cancel()
        if let espera {
            resolver(espera.id, con: .failure(.desconectado))
        }
        await enlace.cerrar()
    }

    // MARK: - Entrada

    private func escuchar() {
        guard escucha == nil, !cerrado else { return }
        let entrada = self.entrada
        escucha = Task { [weak self] in
            for await trozo in entrada {
                guard let self else { return }
                await self.recibir(trozo)
            }
            await self?.cerrar()
        }
    }

    private func recibir(_ trozo: [UInt8]) {
        let resultado: Result<String, ErrorCanal>
        switch acumulador.anadir(trozo) {
        case .incompleta: return
        case .completa(let texto): resultado = .success(texto)
        case .demasiadoLarga: resultado = .failure(.respuestaDemasiadoLarga)
        }
        if let espera {
            resolver(espera.id, con: resultado)
        } else if ocupado {
            respuestaAdelantada = resultado
        }
        // Sin petición en curso: bytes sueltos del adaptador, se descartan.
    }

    // MARK: - Espera con tiempo máximo

    private func esperarRespuesta(_ tiempoMaximo: Duration) async -> Result<String, ErrorCanal> {
        if let adelantada = respuestaAdelantada {
            respuestaAdelantada = nil
            return adelantada
        }
        if cerrado { return .failure(.desconectado) }

        siguienteId &+= 1
        let id = siguienteId
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuacion in
                espera = (id, continuacion)
                temporizador = Task { [weak self] in
                    try? await Task.sleep(for: tiempoMaximo)
                    guard !Task.isCancelled else { return }
                    await self?.resolver(id, con: .failure(.tiempoAgotado))
                }
            }
        } onCancel: {
            Task { [weak self] in await self?.resolver(id, con: .failure(.tiempoAgotado)) }
        }
    }

    private func resolver(_ id: UInt64, con resultado: Result<String, ErrorCanal>) {
        guard let actual = espera, actual.id == id else { return }
        espera = nil
        temporizador?.cancel()
        temporizador = nil
        actual.continuacion.resume(returning: resultado)
    }

    // MARK: - Turnos

    private func tomarTurno() async {
        guard ocupado else {
            ocupado = true
            return
        }
        await withCheckedContinuation { turnos.append($0) }
    }

    private func soltarTurno() {
        respuestaAdelantada = nil
        if turnos.isEmpty {
            ocupado = false
        } else {
            // El turno pasa directamente al siguiente: `ocupado` sigue en true.
            turnos.removeFirst().resume()
        }
    }
}
