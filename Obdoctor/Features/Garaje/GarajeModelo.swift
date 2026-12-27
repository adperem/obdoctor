import Foundation
import Garaje
import Observation

/// El garaje para las vistas: cada cambio se guarda y deja los avisos al día.
@MainActor
@Observable
final class GarajeModelo {
    enum Problema: Equatable {
        /// El archivo no se entendía: se ha apartado y se empieza de cero.
        case danado
        case noSePuedeLeer
        case noSePuedeGuardar
        case lleno
        case datosNoValidos
    }

    private(set) var garaje = Garaje()
    var problema: Problema?

    @ObservationIgnored private let almacen: AlmacenGaraje
    /// Sin haber podido leer el archivo no se guarda encima.
    @ObservationIgnored private var cargado = false

    nonisolated static let carpetaPorDefecto = URL.applicationSupportDirectory.appending(path: "Obdoctor", directoryHint: .isDirectory)

    init(carpeta: URL = GarajeModelo.carpetaPorDefecto) {
        almacen = AlmacenGaraje(archivo: carpeta.appending(path: "garaje.json"))
        cargar()
    }

    /// Se vuelve a llamar al activar la app: con el iPhone bloqueado el archivo no se puede leer.
    func cargar() {
        guard !cargado else { return }
        do throws(ErrorAlmacen) {
            garaje = try almacen.cargar()
            cargado = true
        } catch {
            switch error {
            case .danado:
                garaje = Garaje()
                cargado = true
                problema = .danado
            case .lectura, .escritura:
                problema = .noSePuedeLeer
            }
        }
    }

    /// Aplica un cambio y lo guarda. Devuelve false, con `problema`, si no se ha podido.
    @discardableResult
    func cambiar(_ operacion: (inout Garaje) throws -> Void) -> Bool {
        guard cargado else {
            problema = .noSePuedeLeer
            return false
        }
        var nuevo = garaje
        do {
            try operacion(&nuevo)
        } catch ErrorGaraje.lleno {
            problema = .lleno
            return false
        } catch {
            problema = .datosNoValidos
            return false
        }
        do throws(ErrorAlmacen) {
            try almacen.guardar(nuevo)
        } catch {
            problema = .noSePuedeGuardar
            return false
        }
        garaje = nuevo
        return true
    }

    /// Borra todos los coches con su historial.
    func borrarTodo() {
        if cambiar({ $0 = Garaje() }) {
            almacen.borrarApartados()
        }
    }
}
