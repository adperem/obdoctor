import CoreBluetooth
import Foundation
import ObdNucleo

public enum ErrorBLE: Error, Equatable, Sendable {
    case bluetoothApagado
    case sinPermiso
    case noDisponible
    case adaptadorNoEncontrado
    case tiempoAgotado
    /// El dispositivo no tiene ninguno de los perfiles conocidos de adaptador OBD-II.
    case perfilDesconocido
    case fallo
}

public struct AdaptadorEncontrado: Sendable, Hashable, Identifiable {
    public let id: UUID
    public let nombre: String?
    /// RSSI en dBm. Sirve para ordenar la lista: el más cercano suele ser el del coche.
    public let intensidad: Int
}

/// Búsqueda y conexión con adaptadores OBD-II por Bluetooth LE.
///
/// Todo ocurre en el hilo principal: el gestor se crea con la cola principal y los mensajes por segundo
/// de un ELM327 son pocos. Crear el gestor es lo que hace que iOS pida el permiso de Bluetooth, así que
/// `activar()` se llama cuando el usuario pulsa Conectar, o al arrancar si ya hay un adaptador recordado
/// (para la restauración de estado, que exige crearlo en cada arranque con el mismo identificador).
@MainActor
public final class CentralBLE: NSObject {
    /// Identificador de restauración. Constante: si cambia, iOS no devuelve la conexión al relanzar la app.
    public static let identificadorRestauracion = "obdoctor.central.ble"

    private var central: CBCentralManager?
    private var esperasEstado: [CheckedContinuation<Void, Never>] = []
    private var busqueda: AsyncStream<AdaptadorEncontrado>.Continuation?
    /// Numera las búsquedas: el aviso de cierre de una vieja no debe parar la nueva.
    private var numeroBusqueda = 0
    /// Referencias fuertes a los periféricos vistos: si se sueltan, Core Bluetooth cancela su conexión.
    private var vistos: [UUID: CBPeripheral] = [:]
    private var restaurados: [UUID: CBPeripheral] = [:]
    private var conexion: ConexionBLE?

    private static let maximoVistos = 64

    public override init() {
        super.init()
    }

    public func activar() {
        guard central == nil else { return }
        var opciones: [String: Any] = [:]
        #if os(iOS)
        opciones[CBCentralManagerOptionRestoreIdentifierKey] = Self.identificadorRestauracion
        #endif
        central = CBCentralManager(delegate: self, queue: nil, options: opciones)
    }

    /// Adaptadores con alguno de los servicios conocidos. La búsqueda para al terminar el flujo o al conectar.
    public func buscar() async throws(ErrorBLE) -> AsyncStream<AdaptadorEncontrado> {
        let central = try await centralEncendido()
        detenerBusqueda()
        let (flujo, continuacion) = AsyncStream.makeStream(
            of: AdaptadorEncontrado.self,
            bufferingPolicy: .bufferingNewest(Self.maximoVistos)
        )
        numeroBusqueda += 1
        let numero = numeroBusqueda
        continuacion.onTermination = { _ in
            Task { @MainActor [weak self] in self?.terminarBusqueda(numero) }
        }
        busqueda = continuacion
        central.scanForPeripherals(
            withServices: PerfilBLE.servicios.map { CBUUID(string: $0) },
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
        return flujo
    }

    public func detenerBusqueda() {
        guard let continuacion = busqueda else { return }
        busqueda = nil
        if central?.state == .poweredOn {
            central?.stopScan()
        }
        continuacion.finish()
    }

    private func terminarBusqueda(_ numero: Int) {
        guard numero == numeroBusqueda else { return }
        detenerBusqueda()
    }

    /// Conecta con el adaptador y devuelve el canal listo para el `Escaner`. Solo hay una conexión a la vez.
    /// El tiempo máximo es propio: `connect` de Core Bluetooth no caduca nunca.
    public func conectar(_ id: UUID, tiempoMaximo: Duration = .seconds(10)) async throws(ErrorBLE) -> CanalSerie {
        let central = try await centralEncendido()
        detenerBusqueda()
        desconectar()
        guard let periferico = vistos[id] ?? restaurados[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first
        else { throw ErrorBLE.adaptadorNoEncontrado }

        let nueva = ConexionBLE(periferico: periferico)
        conexion = nueva
        if periferico.state == .connected {
            nueva.conectado()
        } else {
            central.connect(periferico, options: nil)
        }
        switch await nueva.esperarPreparada(tiempoMaximo: tiempoMaximo) {
        case .success(let canal):
            return canal
        case .failure(let error):
            central.cancelPeripheralConnection(periferico)
            if conexion === nueva { conexion = nil }
            throw error
        }
    }

    /// Termina la sesión: cancela la conexión y no deja nada pendiente que despierte la app.
    public func desconectar() {
        guard let actual = conexion else { return }
        conexion = nil
        central?.cancelPeripheralConnection(actual.periferico)
        actual.cerrar(con: .fallo)
    }

    private func centralEncendido() async throws(ErrorBLE) -> CBCentralManager {
        activar()
        guard let central else { throw ErrorBLE.noDisponible }
        while central.state == .unknown || central.state == .resetting {
            await withCheckedContinuation { esperasEstado.append($0) }
        }
        switch central.state {
        case .poweredOn: return central
        case .poweredOff: throw ErrorBLE.bluetoothApagado
        case .unauthorized: throw ErrorBLE.sinPermiso
        default: throw ErrorBLE.noDisponible
        }
    }
}

// Las llamadas llegan por la cola principal (el gestor se crea con `queue: nil`), así que el aislamiento
// en el actor principal se cumple; `@preconcurrency` deja que el sistema lo compruebe en ejecución.
extension CentralBLE: @preconcurrency CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let esperas = esperasEstado
        esperasEstado.removeAll()
        esperas.forEach { $0.resume() }
        if central.state != .poweredOn {
            detenerBusqueda()
            if let actual = conexion {
                conexion = nil
                actual.cerrar(con: .bluetoothApagado)
            }
        }
    }

    public func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let perifericos = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        for periferico in perifericos {
            restaurados[periferico.identifier] = periferico
        }
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        guard let busqueda else { return }
        if vistos[peripheral.identifier] == nil, vistos.count >= Self.maximoVistos { return }
        vistos[peripheral.identifier] = peripheral
        let nombre = peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String
        busqueda.yield(AdaptadorEncontrado(id: peripheral.identifier, nombre: nombre, intensidad: RSSI.intValue))
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard let actual = conexion, actual.periferico === peripheral else { return }
        actual.conectado()
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        guard let actual = conexion, actual.periferico === peripheral else { return }
        conexion = nil
        actual.cerrar(con: .fallo)
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        guard let actual = conexion, actual.periferico === peripheral else { return }
        conexion = nil
        actual.cerrar(con: .fallo)
    }
}

/// Una conexión con un adaptador: descubre el perfil, se suscribe a las notificaciones y hace de enlace
/// serie para el `CanalSerie`.
@MainActor
final class ConexionBLE: NSObject {
    let periferico: CBPeripheral

    private var preparacion: CheckedContinuation<Result<CanalSerie, ErrorBLE>, Never>?
    private var temporizadorPreparacion: Task<Void, Never>?

    private var caracteristicaEscritura: CBCharacteristic?
    private var tipoEscritura: TipoEscritura = .conRespuesta
    private var entrada: AsyncStream<[UInt8]>.Continuation?

    private var esperaEscritura: CheckedContinuation<Result<Void, ErrorCanal>, Never>?
    private var temporizadorEscritura: Task<Void, Never>?
    private var cerrada = false

    /// Lo que puede tardar la pila Bluetooth en confirmar un trozo o en dejar escribir de nuevo.
    private static let tiempoEscritura: Duration = .seconds(2)

    init(periferico: CBPeripheral) {
        self.periferico = periferico
        super.init()
        periferico.delegate = self
    }

    func esperarPreparada(tiempoMaximo: Duration) async -> Result<CanalSerie, ErrorBLE> {
        if cerrada { return .failure(.fallo) }
        return await withCheckedContinuation { continuacion in
            preparacion = continuacion
            temporizadorPreparacion = Task { [weak self] in
                try? await Task.sleep(for: tiempoMaximo)
                guard !Task.isCancelled else { return }
                self?.terminarPreparacion(.failure(.tiempoAgotado))
            }
        }
    }

    func conectado() {
        periferico.delegate = self
        periferico.discoverServices(PerfilBLE.servicios.map { CBUUID(string: $0) })
    }

    func cerrar(con error: ErrorBLE) {
        cerrada = true
        entrada?.finish()
        entrada = nil
        resolverEscritura(.failure(.desconectado))
        terminarPreparacion(.failure(error))
    }

    private func terminarPreparacion(_ resultado: Result<CanalSerie, ErrorBLE>) {
        guard let continuacion = preparacion else { return }
        preparacion = nil
        temporizadorPreparacion?.cancel()
        temporizadorPreparacion = nil
        continuacion.resume(returning: resultado)
    }

    private func resolverEscritura(_ resultado: Result<Void, ErrorCanal>) {
        guard let continuacion = esperaEscritura else { return }
        esperaEscritura = nil
        temporizadorEscritura?.cancel()
        temporizadorEscritura = nil
        continuacion.resume(returning: resultado)
    }

    /// Espera a `didWriteValueFor` (con respuesta) o a `peripheralIsReady` (sin respuesta).
    private func esperarEscritura() async throws(ErrorCanal) {
        let resultado: Result<Void, ErrorCanal> = await withCheckedContinuation { continuacion in
            esperaEscritura = continuacion
            temporizadorEscritura = Task { [weak self] in
                try? await Task.sleep(for: ConexionBLE.tiempoEscritura)
                guard !Task.isCancelled else { return }
                self?.resolverEscritura(.failure(.tiempoAgotado))
            }
        }
        try resultado.get()
    }
}

extension ConexionBLE: EnlaceSerie {
    func escribir(_ bytes: [UInt8]) async throws(ErrorCanal) {
        guard !cerrada, let caracteristica = caracteristicaEscritura else { throw ErrorCanal.desconectado }
        let tamano = Troceador.tamanoTrozo(
            tipo: tipoEscritura,
            conRespuesta: periferico.maximumWriteValueLength(for: .withResponse),
            sinRespuesta: periferico.maximumWriteValueLength(for: .withoutResponse)
        )
        for trozo in Troceador.trozos(bytes, maximo: tamano) {
            switch tipoEscritura {
            case .sinRespuesta:
                // Core Bluetooth no avisa de una escritura sin respuesta perdida: se respeta su control de flujo.
                if !periferico.canSendWriteWithoutResponse {
                    try await esperarEscritura()
                }
                periferico.writeValue(Data(trozo), for: caracteristica, type: .withoutResponse)
            case .conRespuesta:
                periferico.writeValue(Data(trozo), for: caracteristica, type: .withResponse)
                try await esperarEscritura()
            }
            guard !cerrada else { throw ErrorCanal.desconectado }
        }
    }
}

extension ConexionBLE: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard
            error == nil,
            let servicio = peripheral.services?.first(where: { PerfilBLE.perfil(paraServicio: $0.uuid.uuidString) != nil }),
            let perfil = PerfilBLE.perfil(paraServicio: servicio.uuid.uuidString)
        else {
            terminarPreparacion(.failure(.perfilDesconocido))
            return
        }
        let buscadas = Set([perfil.notificacion, perfil.escritura]).map { CBUUID(string: $0) }
        peripheral.discoverCharacteristics(buscadas, for: servicio)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        guard
            error == nil,
            let perfil = PerfilBLE.perfil(paraServicio: service.uuid.uuidString),
            let caracteristicas = service.characteristics
        else {
            terminarPreparacion(.failure(.perfilDesconocido))
            return
        }
        let descubiertas = caracteristicas.map {
            CaracteristicaDescubierta(uuid: $0.uuid.uuidString, propiedades: PropiedadesCaracteristica($0.properties))
        }
        guard
            let configuracion = perfil.configuracion(caracteristicas: descubiertas),
            let lectura = caracteristicas.first(where: { $0.uuid.uuidString.uppercased() == perfil.notificacion }),
            let escritura = caracteristicas.first(where: { $0.uuid.uuidString.uppercased() == perfil.escritura })
        else {
            terminarPreparacion(.failure(.perfilDesconocido))
            return
        }
        caracteristicaEscritura = escritura
        tipoEscritura = configuracion.tipoEscritura
        // No se envía nada hasta que el sistema confirme la suscripción (didUpdateNotificationStateFor).
        peripheral.setNotifyValue(true, for: lectura)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard preparacion != nil else { return }
        guard error == nil, characteristic.isNotifying else {
            terminarPreparacion(.failure(.fallo))
            return
        }
        let (flujo, continuacion) = AsyncStream.makeStream(of: [UInt8].self, bufferingPolicy: .bufferingNewest(256))
        entrada = continuacion
        terminarPreparacion(.success(CanalSerie(enlace: self, entrada: flujo)))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard error == nil, let valor = characteristic.value, !valor.isEmpty else { return }
        entrada?.yield([UInt8](valor))
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        resolverEscritura(error == nil ? .success(()) : .failure(.desconectado))
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        resolverEscritura(.success(()))
    }
}

extension PropiedadesCaracteristica {
    init(_ propiedades: CBCharacteristicProperties) {
        var resultado: PropiedadesCaracteristica = []
        if propiedades.contains(.notify) { resultado.insert(.notifica) }
        if propiedades.contains(.indicate) { resultado.insert(.indica) }
        if propiedades.contains(.write) { resultado.insert(.escribe) }
        if propiedades.contains(.writeWithoutResponse) { resultado.insert(.escribeSinRespuesta) }
        self = resultado
    }
}
