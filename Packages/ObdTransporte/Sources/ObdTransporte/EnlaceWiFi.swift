import Foundation
import Network
import ObdNucleo
import Synchronization

// Único archivo de producción con Network (scripts/red-local-permitida.txt): TCP hacia el adaptador
// OBD-II Wi-Fi, siempre a una IPv4 privada validada por DireccionAdaptador. Sin servidor, sin Bonjour y
// solo en primer plano: la app cierra el canal al pasar a segundo plano y lo reabre al volver.

public enum ErrorWiFi: Error, Equatable, Sendable {
    /// No respondió a tiempo. Lo más habitual: el iPhone no está en la red del adaptador, iOS no usa esa
    /// red porque no tiene internet, otro dispositivo ya está conectado o falta el permiso de red local.
    case tiempoAgotado
    case rechazada
    case fallo
}

public enum ConectorWiFi {
    /// Abre la conexión TCP y devuelve el canal listo para el `Escaner`. Llamar solo tras una acción del
    /// usuario y en primer plano: así sale la alerta del permiso de red local la primera vez.
    /// El estado `waiting` es normal (por ejemplo, mientras el usuario responde a esa alerta): se espera
    /// hasta el tiempo máximo propio.
    public static func conectar(
        a direccion: DireccionAdaptador,
        tiempoMaximo: Duration = .seconds(10)
    ) async throws(ErrorWiFi) -> CanalSerie {
        guard let puerto = NWEndpoint.Port(rawValue: direccion.puerto) else { throw ErrorWiFi.fallo }
        let parametros = NWParameters.tcp
        parametros.prohibitedInterfaceTypes = [.cellular]
        let conexion = NWConnection(host: NWEndpoint.Host(direccion.ip), port: puerto, using: parametros)
        let cola = DispatchQueue(label: "obdoctor.wifi")

        let resultado: Result<Void, ErrorWiFi> = await withCheckedContinuation { continuacion in
            let unaVez = ReanudarUnaVez(continuacion)
            conexion.stateUpdateHandler = { estado in
                switch estado {
                case .ready: unaVez.resolver(.success(()))
                case .failed(let error): unaVez.resolver(.failure(traducir(error)))
                case .cancelled: unaVez.resolver(.failure(.fallo))
                default: break
                }
            }
            conexion.start(queue: cola)
            Task {
                try? await Task.sleep(for: tiempoMaximo)
                unaVez.resolver(.failure(.tiempoAgotado))
            }
        }
        if case .failure(let error) = resultado {
            conexion.stateUpdateHandler = nil
            conexion.cancel()
            throw error
        }

        let (flujo, entrada) = AsyncStream.makeStream(of: [UInt8].self, bufferingPolicy: .bufferingNewest(256))
        conexion.stateUpdateHandler = { estado in
            switch estado {
            case .failed, .cancelled: entrada.finish()
            default: break
            }
        }
        let enlace = EnlaceWiFi(conexion: conexion, entrada: entrada)
        enlace.recibir()
        return CanalSerie(enlace: enlace, entrada: flujo)
    }

    private static func traducir(_ error: NWError) -> ErrorWiFi {
        if case .posix(let codigo) = error, codigo == .ECONNREFUSED { return .rechazada }
        return .fallo
    }
}

/// Enlace serie sobre una conexión TCP ya abierta.
final class EnlaceWiFi: EnlaceSerie {
    private let conexion: NWConnection
    private let entrada: AsyncStream<[UInt8]>.Continuation

    /// Tamaño máximo de cada lectura. El acumulador del canal limita la respuesta completa.
    private static let maximoLectura = 1024

    init(conexion: NWConnection, entrada: AsyncStream<[UInt8]>.Continuation) {
        self.conexion = conexion
        self.entrada = entrada
    }

    func escribir(_ bytes: [UInt8]) async throws(ErrorCanal) {
        let resultado: Result<Void, ErrorCanal> = await withCheckedContinuation { continuacion in
            conexion.send(content: Data(bytes), completion: .contentProcessed { error in
                continuacion.resume(returning: error == nil ? .success(()) : .failure(.desconectado))
            })
        }
        try resultado.get()
    }

    func cerrar() async {
        conexion.cancel()
        entrada.finish()
    }

    func recibir() {
        conexion.receive(minimumIncompleteLength: 1, maximumLength: Self.maximoLectura) { [self] datos, _, completo, error in
            if let datos, !datos.isEmpty {
                entrada.yield([UInt8](datos))
            }
            if completo || error != nil {
                entrada.finish()
                conexion.cancel()
                return
            }
            recibir()
        }
    }
}

/// Reanuda una continuación una sola vez, la llame quien la llame primero (estado de la conexión o tiempo).
private final class ReanudarUnaVez: Sendable {
    private let continuacion: Mutex<CheckedContinuation<Result<Void, ErrorWiFi>, Never>?>

    init(_ continuacion: CheckedContinuation<Result<Void, ErrorWiFi>, Never>) {
        self.continuacion = Mutex(continuacion)
    }

    func resolver(_ resultado: Result<Void, ErrorWiFi>) {
        continuacion.withLock { $0.take() }?.resume(returning: resultado)
    }
}
