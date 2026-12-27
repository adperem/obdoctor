import Foundation
import Observation
import StoreKit

/// Las compras con StoreKit 2, sin SDK de terceros y sin servidor (ADR-0022).
///
/// La compilación para instalar fuera de la App Store lleva la condición `PRO_INCLUIDO`: ahí no hay tienda
/// que cobre, así que todo está incluido (ADR-0031).
@MainActor
@Observable
final class Tienda {
    enum ProductoID {
        static let proAnual = "com.adperem.obdoctor.pro.anual"
        static let proSiempre = "com.adperem.obdoctor.pro.siempre"
        static let informe = "com.adperem.obdoctor.informe"
        static let informePro = "com.adperem.obdoctor.informe.pro"

        static let todos = [proAnual, proSiempre, informe, informePro]
    }

    enum Problema: Equatable {
        case pendiente
        case fallo
        case sinCompras
    }

    #if PRO_INCLUIDO
    static let todoIncluido = true
    #else
    static let todoIncluido = false
    #endif

    private(set) var productos: [Product] = []
    private(set) var proComprado = false
    /// El Pro actual es la prueba gratis: el informe no sale a mitad de precio.
    private(set) var enPrueba = false
    /// Informes comprados y todavía sin usar.
    private(set) var informes: Int
    var problema: Problema?

    var esPro: Bool { Self.todoIncluido || proComprado }
    var puedeHacerInforme: Bool { Self.todoIncluido || informes > 0 }

    @ObservationIgnored private let ajustes: UserDefaults
    @ObservationIgnored private var escucha: Task<Void, Never>?

    private static let claveInformes = "tienda.informes"
    private static let claveProcesadas = "tienda.transacciones"

    init(ajustes: UserDefaults = .standard) {
        self.ajustes = ajustes
        informes = ajustes.integer(forKey: Self.claveInformes)
    }

    var proAnual: Product? { producto(ProductoID.proAnual) }
    var proSiempre: Product? { producto(ProductoID.proSiempre) }
    var informe: Product? { producto(proComprado && !enPrueba ? ProductoID.informePro : ProductoID.informe) }

    private func producto(_ id: String) -> Product? {
        productos.first { $0.id == id }
    }

    /// Carga los productos, los derechos y las compras sin terminar, y sigue atenta a las nuevas.
    func arrancar() async {
        guard !Self.todoIncluido, escucha == nil else { return }
        escucha = Task { [weak self] in
            for await resultado in Transaction.updates {
                await self?.procesar(resultado)
            }
        }
        for await resultado in Transaction.unfinished {
            await procesar(resultado)
        }
        await actualizarDerechos()
        await cargarProductos()
    }

    func cargarProductos() async {
        productos = (try? await Product.products(for: ProductoID.todos)) ?? []
    }

    /// Lo que devuelve la hoja de compra.
    func terminar(_ compra: Product.PurchaseResult) async {
        switch compra {
        case .success(let resultado): await procesar(resultado)
        case .pending: problema = .pendiente
        case .userCancelled: break
        @unknown default: break
        }
    }

    func restaurar() async {
        do {
            try await AppStore.sync()
        } catch {
            problema = .fallo
        }
        await actualizarDerechos()
        if !proComprado { problema = .sinCompras }
    }

    /// Gasta un informe. False si no queda ninguno.
    func usarInforme() -> Bool {
        if Self.todoIncluido { return true }
        guard informes > 0 else { return false }
        informes -= 1
        ajustes.set(informes, forKey: Self.claveInformes)
        return true
    }

    private func procesar(_ resultado: VerificationResult<Transaction>) async {
        guard case .verified(let transaccion) = resultado else {
            problema = .fallo
            return
        }
        if transaccion.productID == ProductoID.informe || transaccion.productID == ProductoID.informePro {
            sumarInforme(transaccion)
        }
        await transaccion.finish()
        await actualizarDerechos()
    }

    /// Una sola vez por transacción: StoreKit puede entregarla varias.
    private func sumarInforme(_ transaccion: Transaction) {
        var procesadas = ajustes.stringArray(forKey: Self.claveProcesadas) ?? []
        let id = String(transaccion.id)
        guard !procesadas.contains(id), transaccion.revocationDate == nil else { return }
        procesadas.append(id)
        informes += 1
        ajustes.set(informes, forKey: Self.claveInformes)
        ajustes.set(Array(procesadas.suffix(200)), forKey: Self.claveProcesadas)
    }

    private func actualizarDerechos() async {
        var pro = false
        var prueba = false
        for await resultado in Transaction.currentEntitlements {
            guard case .verified(let transaccion) = resultado, transaccion.revocationDate == nil else { continue }
            if transaccion.productID == ProductoID.proSiempre {
                pro = true
                prueba = false
                break
            }
            if transaccion.productID == ProductoID.proAnual {
                pro = true
                prueba = transaccion.offer?.type == .introductory
            }
        }
        proComprado = pro
        enPrueba = prueba
    }
}
