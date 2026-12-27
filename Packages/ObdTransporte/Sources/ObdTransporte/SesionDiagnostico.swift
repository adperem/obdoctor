import Foundation
import ObdNucleo
import Observation

public enum TipoConexion: Sendable, Equatable {
    case demo
    case bluetooth
    case wifi
}

/// Lo visto en la tensión de la batería durante un rato.
/// La lectura que una pantalla guarda para su informe.
public struct LecturaParaInforme: Sendable {
    public let resultado: ResultadoEscaneo
    public let fecha: Date
    public let esDemostracion: Bool
    public let tensionBateria: Double?
    let conexion: Int
}

public struct MedidaBateria: Equatable, Sendable {
    public let minima: Double
    public let maxima: Double
    /// La media de las muestras.
    public let media: Double
    /// Revoluciones al terminar. Nil si el coche no las da.
    public let revoluciones: Double?

    public init(minima: Double, maxima: Double, media: Double, revoluciones: Double?) {
        self.minima = minima
        self.maxima = maxima
        self.media = media
        self.revoluciones = revoluciones
    }
}

/// Lo que puede salir mal en una sesión, ya traducido para explicárselo al usuario.
public enum FalloSesion: Error, Equatable, Sendable, CaseIterable {
    case bluetoothApagado
    case sinPermisoBluetooth
    case bluetoothNoDisponible
    case adaptadorNoEncontrado
    case perfilDesconocido
    case conexionFallida
    case direccionInvalida
    case wifiSinRespuesta
    case wifiRechazada
    case adaptadorNoResponde
    case adaptadorNoCompatible
    case sinContacto
    case protocoloNoAdmitido
    case desconectado
    case comunicacion
    case motorEnMarcha
    case cocheEnMovimiento
    case paradaSinComprobar
    case confirmacionCaducada
    case borradoSinConfirmar

    init(_ error: ErrorBLE) {
        switch error {
        case .bluetoothApagado: self = .bluetoothApagado
        case .sinPermiso: self = .sinPermisoBluetooth
        case .noDisponible: self = .bluetoothNoDisponible
        case .adaptadorNoEncontrado: self = .adaptadorNoEncontrado
        case .tiempoAgotado: self = .adaptadorNoResponde
        case .perfilDesconocido: self = .perfilDesconocido
        case .fallo: self = .conexionFallida
        }
    }

    init(_ error: ErrorWiFi) {
        switch error {
        case .tiempoAgotado: self = .wifiSinRespuesta
        case .rechazada: self = .wifiRechazada
        case .fallo: self = .conexionFallida
        }
    }

    init(_ error: ErrorEscaner) {
        switch error {
        case .adaptadorNoResponde: self = .adaptadorNoResponde
        case .adaptadorNoCompatible: self = .adaptadorNoCompatible
        case .sinContacto: self = .sinContacto
        case .protocoloNoAdmitido: self = .protocoloNoAdmitido
        case .desconectado, .sinConectar, .cancelado: self = .desconectado
        case .motorEnMarcha: self = .motorEnMarcha
        case .cocheEnMovimiento: self = .cocheEnMovimiento
        case .paradaSinComprobar: self = .paradaSinComprobar
        case .listaBlanca(.confirmacionCaducada): self = .confirmacionCaducada
        case .borradoSinRespuesta: self = .borradoSinConfirmar
        case .comunicacion, .listaBlanca: self = .comunicacion
        }
    }

    /// Tras estos fallos ya no hay adaptador con el que hablar: la sesión vuelve al principio.
    var cierraLaSesion: Bool {
        switch self {
        case .comunicacion, .motorEnMarcha, .cocheEnMovimiento, .paradaSinComprobar, .confirmacionCaducada, .borradoSinConfirmar: false
        default: true
        }
    }
}

/// Estado de la conexión con el adaptador y del último escaneo, para las vistas.
///
/// Las vistas solo leen el estado y llaman a estos métodos. Todo en el hilo principal: los cambios
/// llegan a SwiftUI sin saltos de hilo, y el trabajo pesado (el escaneo) ocurre en los actores de
/// `Escaner` y `CanalSerie`.
@MainActor
@Observable
public final class SesionDiagnostico {
    public enum Fase: Equatable, Sendable {
        case inactiva
        case buscando
        case conectando
        case conectada
        case escaneando
        case borrando
        case enVivo
        case midiendo
    }

    public private(set) var fase: Fase = .inactiva
    public private(set) var tipo: TipoConexion?
    /// Adaptadores Bluetooth vistos en la búsqueda, el de mejor señal primero.
    public private(set) var adaptadores: [AdaptadorEncontrado] = []
    public private(set) var informacion: InformacionAdaptador?
    /// Se conserva al desconectar, para seguir viéndolo.
    public private(set) var resultado: ResultadoEscaneo?
    /// De qué conexión salió `resultado`: una lectura de demostración nunca pasa por real.
    public private(set) var tipoResultado: TipoConexion?
    /// Cuándo se hizo `resultado`.
    public private(set) var fechaResultado: Date?
    @ObservationIgnored private var escaneosCompletados = 0
    /// Cuenta las conexiones logradas.
    public private(set) var numeroConexion = 0
    /// Lo que contesta el usuario a "¿el testigo parpadea?". El OBD no lo distingue. Nil sin responder.
    public var testigoParpadea: Bool?
    /// La última lectura en vivo. Nil hasta que llega la primera.
    public private(set) var lecturaEnVivo: LecturaEnVivo?
    /// Lecturas en vivo recibidas. Cambia aunque los datos sean los mismos.
    public private(set) var numeroLecturas = 0
    /// La última tensión leída mientras se mide la batería.
    public private(set) var tensionMedida: Double?
    /// El último fallo. La vista lo borra al cerrar el aviso.
    public var fallo: FalloSesion?

    @ObservationIgnored private let tiempos: TiemposEscaner
    @ObservationIgnored private var escaner: Escaner?
    @ObservationIgnored private var canalSerie: CanalSerie?
    @ObservationIgnored private var central: CentralBLE?
    @ObservationIgnored private var tareaBusqueda: Task<Void, Never>?
    /// Cambia en cada conexión y desconexión: un resultado que llega tarde de un intento anterior se descarta.
    @ObservationIgnored private var intento = 0

    public init(tiempos: TiemposEscaner = TiemposEscaner()) {
        self.tiempos = tiempos
    }

    public var estaConectada: Bool { fase == .conectada || estaHablandoConElCoche }

    /// Hay un escaneo, un borrado, una lectura en vivo o una medida de la batería en curso.
    public var estaHablandoConElCoche: Bool {
        fase == .escaneando || fase == .borrando || fase == .enVivo || fase == .midiendo
    }

    // MARK: - Conexión

    /// Coche de demostración, o cualquier canal ya abierto.
    public func conectar(canal: any CanalELM, tipo: TipoConexion = .demo) async {
        await conectar(tipo) { .success(canal) }
    }

    public func conectarWiFi(ip: String, puerto: Int) async {
        guard let direccion = DireccionAdaptador(ip: ip, puerto: puerto) else {
            fallo = .direccionInvalida
            return
        }
        await conectar(.wifi) {
            do throws(ErrorWiFi) {
                let canal = try await ConectorWiFi.conectar(a: direccion)
                self.canalSerie = canal
                return .success(canal)
            } catch {
                return .failure(FalloSesion(error))
            }
        }
    }

    public func conectarBluetooth(_ id: UUID) async {
        let central = centralBLE()
        await conectar(.bluetooth) {
            do throws(ErrorBLE) {
                let canal = try await central.conectar(id)
                self.canalSerie = canal
                return .success(canal)
            } catch {
                return .failure(FalloSesion(error))
            }
        }
    }

    private func conectar(_ tipo: TipoConexion, abrir: () async -> Result<any CanalELM, FalloSesion>) async {
        guard fase == .inactiva || fase == .buscando else { return }
        detenerBusqueda()
        intento += 1
        let este = intento
        fallo = nil
        informacion = nil
        self.tipo = tipo
        fase = .conectando

        let canal: any CanalELM
        switch await abrir() {
        case .success(let abierto): canal = abierto
        case .failure(let error):
            guard intento == este else { return }
            volverAlPrincipio(con: error)
            return
        }

        let escaner = Escaner(canal: canal, tiempos: tiempos)
        do throws(ErrorEscaner) {
            let informacion = try await escaner.conectar()
            guard intento == este else { return }
            self.escaner = escaner
            self.informacion = informacion
            olvidarResultado()
            testigoParpadea = nil
            numeroConexion += 1
            fase = .conectada
        } catch {
            guard intento == este else { return }
            await cerrarTransporte()
            volverAlPrincipio(con: FalloSesion(error))
        }
    }

    /// Termina la sesión. El resultado del último escaneo se conserva.
    public func desconectar() async {
        intento += 1
        detenerBusqueda()
        await cerrarTransporte()
        escaner = nil
        informacion = nil
        lecturaEnVivo = nil
        tensionMedida = nil
        tipo = nil
        fase = .inactiva
    }

    /// Por Wi-Fi el socket no sobrevive a la suspensión: se cierra al salir y el usuario reconecta al
    /// volver. Por Bluetooth LE la conexión sigue (bluetooth-central).
    public func pasarASegundoPlano() async {
        if tipo == .wifi {
            await desconectar()
        }
    }

    // MARK: - Escaneo

    public func escanear() async {
        guard fase == .conectada, let escaner else { return }
        let este = intento
        fallo = nil
        fase = .escaneando
        do throws(ErrorEscaner) {
            let resultado = try await escaner.escanear()
            guard intento == este else { return }
            self.resultado = resultado
            tipoResultado = tipo
            fechaResultado = Date()
            escaneosCompletados += 1
            // Un "no" vale para la lectura en la que se dijo: en la siguiente se vuelve a preguntar.
            // Un "sí" se mantiene hasta que el usuario lo cambie: es lo prudente.
            if testigoParpadea == false { testigoParpadea = nil }
            fase = .conectada
        } catch {
            guard intento == este else { return }
            await terminarOperacion(con: FalloSesion(error))
        }
    }

    /// Escanea y devuelve la lectura nueva, o nil si falla. Para los informes, que no pueden usar una
    /// lectura anterior, quizá de otro coche.
    public func leerParaInforme() async -> LecturaParaInforme? {
        let antes = escaneosCompletados
        await escanear()
        guard escaneosCompletados != antes, let resultado, let fechaResultado else { return nil }
        return LecturaParaInforme(
            resultado: resultado,
            fecha: fechaResultado,
            esDemostracion: tipoResultado == .demo,
            tensionBateria: informacion?.tensionBateria,
            conexion: numeroConexion
        )
    }

    /// Falso si desde esa lectura se ha conectado otra vez: puede ser otro coche.
    public func sigueValiendo(_ lectura: LecturaParaInforme) -> Bool {
        lectura.conexion == numeroConexion
    }

    // MARK: - Datos en vivo

    /// Lecturas seguidas que pueden fallar por errores del bus antes de darlo por perdido.
    private static let fallosSeguidosEnVivo = 3

    /// Lee los datos en vivo una y otra vez hasta que se cancela la tarea, se cierra la sesión o el coche
    /// deja de contestar. La vista lo llama desde `.task`, que se cancela al salir de la pantalla.
    public func seguirEnVivo(cada pausa: Duration = .milliseconds(500)) async {
        // Al volver a la pantalla, la lectura anterior puede estar terminando.
        while fase == .enVivo {
            try? await Task.sleep(for: .milliseconds(50))
            if Task.isCancelled { return }
        }
        guard !Task.isCancelled, fase == .conectada, let escaner else { return }
        let este = intento
        fallo = nil
        lecturaEnVivo = nil
        fase = .enVivo
        var fallosSeguidos = 0
        while !Task.isCancelled {
            // En una tarea aparte, que no hereda la cancelación: cortar una petición a medias dejaría al
            // adaptador contestando a la siguiente.
            let lectura = await Task { () async -> Result<LecturaEnVivo, ErrorEscaner> in
                do throws(ErrorEscaner) {
                    return .success(try await escaner.leerEnVivo())
                } catch {
                    return .failure(error)
                }
            }.value
            guard intento == este else { return }
            switch lectura {
            case .success(let nueva):
                fallosSeguidos = 0
                lecturaEnVivo = nueva
                numeroLecturas += 1
            case .failure(let error):
                fallosSeguidos += 1
                if error != .comunicacion || fallosSeguidos >= Self.fallosSeguidosEnVivo {
                    await terminarOperacion(con: FalloSesion(error))
                    return
                }
            }
            try? await Task.sleep(for: pausa)
            guard intento == este else { return }
        }
        fase = .conectada
    }

    // MARK: - Batería

    /// Lee la tensión una y otra vez durante `duracion`. Nil si no se ha podido leer ninguna vez.
    ///
    /// Al arrancar, algunos adaptadores dejan de contestar un momento por la caída de tensión: esos fallos
    /// se saltan. Solo perder la conexión termina la medida.
    public func medirBateria(durante duracion: Duration, cada pausa: Duration = .milliseconds(100)) async -> MedidaBateria? {
        guard fase == .conectada, let escaner else { return nil }
        let este = intento
        fallo = nil
        tensionMedida = nil
        fase = .midiendo
        var muestras: [Double] = []
        let fin = ContinuousClock.now.advanced(by: duracion)
        repeat {
            // En una tarea aparte, como en los datos en vivo: no se corta una petición a medias.
            let lectura = await Task { () async -> Result<Double?, ErrorEscaner> in
                do throws(ErrorEscaner) {
                    return .success(try await escaner.leerTension())
                } catch {
                    return .failure(error)
                }
            }.value
            guard intento == este else { return nil }
            switch lectura {
            case .success(let tension):
                if let tension {
                    muestras.append(tension)
                    tensionMedida = tension
                }
            case .failure(.desconectado):
                await terminarOperacion(con: .desconectado)
                return nil
            case .failure:
                break
            }
            try? await Task.sleep(for: pausa)
            guard intento == este else { return nil }
        } while !Task.isCancelled && ContinuousClock.now < fin

        var revoluciones: Double?
        do throws(ErrorEscaner) {
            revoluciones = try await escaner.leerRevoluciones()
        } catch {
            // Es un dato de apoyo: sin él, la medida vale igual.
        }
        guard intento == este else { return nil }
        fase = .conectada
        guard let minima = muestras.min(), let maxima = muestras.max() else {
            fallo = .comunicacion
            return nil
        }
        return MedidaBateria(
            minima: minima,
            maxima: maxima,
            media: muestras.reduce(0, +) / Double(muestras.count),
            revoluciones: revoluciones
        )
    }

    // MARK: - Borrado

    /// Borra los códigos (servicio 04) y vuelve a leer el coche. La confirmación la crea la vista cuando
    /// el usuario acepta; `Escaner` comprueba antes que el coche está quieto y el motor parado.
    /// Devuelve true si el coche ha confirmado el borrado, aunque después falle la lectura.
    public func borrarCodigos(_ confirmacion: ConfirmacionBorrado) async -> Bool {
        guard fase == .conectada, let escaner else { return false }
        let este = intento
        fallo = nil
        fase = .borrando
        do throws(ErrorEscaner) {
            try await escaner.borrarCodigos(confirmacion)
        } catch {
            guard intento == este else { return false }
            await terminarOperacion(con: FalloSesion(error))
            return false
        }
        guard intento == este else { return true }
        // La lectura anterior ya no vale: si la nueva falla, mejor ninguna que una con códigos borrados.
        olvidarResultado()
        fase = .conectada
        await escanear()
        return true
    }

    private func olvidarResultado() {
        resultado = nil
        tipoResultado = nil
        fechaResultado = nil
    }

    /// Un fallo al hablar con el coche: cierra la sesión solo si ya no hay adaptador al otro lado.
    private func terminarOperacion(con fallo: FalloSesion) async {
        if fallo.cierraLaSesion {
            await desconectar()
        } else {
            fase = .conectada
        }
        self.fallo = fallo
    }

    // MARK: - Búsqueda Bluetooth LE

    /// Empieza a buscar adaptadores. Es lo que hace que iOS pida el permiso de Bluetooth la primera vez,
    /// así que solo se llama cuando el usuario lo pide.
    public func buscarAdaptadores() {
        guard fase == .inactiva else { return }
        fallo = nil
        adaptadores = []
        fase = .buscando
        let central = centralBLE()
        tareaBusqueda = Task { [weak self] in
            do throws(ErrorBLE) {
                let flujo = try await central.buscar()
                for await adaptador in flujo {
                    self?.anadir(adaptador)
                }
            } catch {
                guard let self, self.fase == .buscando else { return }
                self.fase = .inactiva
                self.fallo = FalloSesion(error)
            }
        }
    }

    public func detenerBusqueda() {
        tareaBusqueda?.cancel()
        tareaBusqueda = nil
        central?.detenerBusqueda()
        if fase == .buscando {
            fase = .inactiva
        }
    }

    private func anadir(_ adaptador: AdaptadorEncontrado) {
        guard fase == .buscando else { return }
        adaptadores.removeAll { $0.id == adaptador.id }
        adaptadores.append(adaptador)
        adaptadores.sort { $0.intensidad > $1.intensidad }
    }

    // MARK: - Transporte

    private func centralBLE() -> CentralBLE {
        if let central { return central }
        let nueva = CentralBLE()
        central = nueva
        return nueva
    }

    private func cerrarTransporte() async {
        let canal = canalSerie
        canalSerie = nil
        if tipo == .bluetooth {
            central?.desconectar()
        }
        await canal?.cerrar()
    }

    private func volverAlPrincipio(con error: FalloSesion) {
        escaner = nil
        informacion = nil
        tipo = nil
        fase = .inactiva
        fallo = error
    }
}
