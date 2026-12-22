import ObdNucleo
import ObdTransporte
import SwiftUI
import UIKit

// Textos de la interfaz para los tipos de los paquetes. Los paquetes no tienen textos de usuario: así
// todo lo traducible está en el catálogo de la app.

extension FalloSesion {
    var mensaje: LocalizedStringKey {
        switch self {
        case .bluetoothApagado: "El Bluetooth está apagado. Actívalo en el Centro de control o en Ajustes."
        case .sinPermisoBluetooth: "Obdoctor no tiene permiso para usar el Bluetooth. Puedes dárselo en Ajustes."
        case .bluetoothNoDisponible: "El Bluetooth no está disponible ahora mismo."
        case .adaptadorNoEncontrado: "No encuentro el adaptador. Comprueba que está enchufado y vuelve a buscarlo."
        case .perfilDesconocido: "Ese dispositivo no parece un adaptador OBD-II compatible."
        case .conexionFallida: "No se ha podido conectar con el adaptador. Vuelve a intentarlo."
        case .direccionInvalida: "Esa dirección no es válida. Tiene que ser la del adaptador, por ejemplo 192.168.0.10."
        case .wifiSinRespuesta: "El adaptador no contesta por Wi-Fi. Mira la ayuda de la pantalla de Wi-Fi: casi siempre es la red o el permiso de red local."
        case .wifiRechazada: "El adaptador ha rechazado la conexión. Puede que otra app u otro teléfono ya esté conectado."
        case .adaptadorNoResponde: "El adaptador no contesta. Desenchúfalo unos segundos y vuelve a probar."
        case .adaptadorNoCompatible: "Este adaptador no entiende comandos básicos. Pasa con algunos clones de mala calidad."
        case .sinContacto: "El adaptador no encuentra el coche. Pon el contacto o arranca el motor y vuelve a probar."
        case .protocoloNoAdmitido: "El coche usa un protocolo que no es de turismos, o el adaptador no lo reconoce."
        case .desconectado: "Se ha perdido la conexión con el adaptador."
        case .comunicacion: "Ha habido errores al hablar con el coche. Vuelve a intentarlo."
        case .motorEnMarcha: "El motor está en marcha y no se ha borrado nada. Para el motor, deja el contacto puesto y vuelve a intentarlo."
        case .cocheEnMovimiento: "El coche se está moviendo y no se ha borrado nada. Aparca, para el motor y vuelve a intentarlo con el contacto puesto."
        case .paradaSinComprobar: "El coche no dice si está parado y no se ha borrado nada. Compruébalo tú, márcalo en la pantalla y vuelve a intentarlo."
        case .confirmacionCaducada: "Ha pasado demasiado tiempo desde que confirmaste y no se ha borrado nada. Vuelve a intentarlo."
        case .borradoSinConfirmar: "El coche no ha confirmado el borrado. Comprueba que el contacto está puesto y vuelve a leerlo para ver qué códigos quedan."
        }
    }

    /// Fallos que se arreglan en Ajustes.
    var llevaAAjustes: Bool {
        self == .sinPermisoBluetooth
    }
}

extension Monitor {
    var nombre: LocalizedStringKey {
        switch self {
        case .fallosEncendido: "Fallos de encendido"
        case .sistemaCombustible: "Sistema de combustible"
        case .componentes: "Componentes"
        case .catalizador: "Catalizador"
        case .catalizadorCalefactado: "Catalizador calefactado"
        case .evaporacion: "Sistema de evaporación"
        case .aireSecundario: "Aire secundario"
        case .sondaLambda: "Sondas lambda"
        case .calentadorSondaLambda: "Calentador de las sondas lambda"
        case .catalizadorNMHC: "Catalizador de hidrocarburos"
        case .nox: "Reducción de NOx"
        case .presionSobrealimentacion: "Presión del turbo"
        case .sensorGasesEscape: "Sensor de gases de escape"
        case .filtroParticulas: "Filtro de partículas"
        case .egr: "EGR y distribución variable"
        }
    }
}

extension Protocolo {
    var nombre: LocalizedStringKey {
        switch self {
        case .sae1850PWM: "SAE J1850 PWM"
        case .sae1850VPW: "SAE J1850 VPW"
        case .iso9141: "ISO 9141-2"
        case .kwp2000Lento: "KWP2000 (inicio lento)"
        case .kwp2000Rapido: "KWP2000 (inicio rápido)"
        case .can11bits500k: "CAN 11 bits, 500 kbit/s"
        case .can29bits500k: "CAN 29 bits, 500 kbit/s"
        case .can11bits250k: "CAN 11 bits, 250 kbit/s"
        case .can29bits250k: "CAN 29 bits, 250 kbit/s"
        }
    }
}

extension TipoConexion {
    var nombre: LocalizedStringKey {
        switch self {
        case .demo: "Coche de demostración"
        case .bluetooth: "Bluetooth"
        case .wifi: "Wi-Fi"
        }
    }
}

/// Aviso común para cualquier fallo de la sesión. Va en la raíz de la navegación, para que salga una
/// sola vez aunque haya varias pantallas apiladas.
struct AvisoFalloSesion: ViewModifier {
    @Environment(SesionDiagnostico.self) private var sesion
    @Environment(\.openURL) private var abrirURL

    func body(content: Content) -> some View {
        let hayFallo = Binding(
            get: { sesion.fallo != nil },
            set: { if !$0 { sesion.fallo = nil } }
        )
        content.alert("No ha funcionado", isPresented: hayFallo, presenting: sesion.fallo) { fallo in
            if fallo.llevaAAjustes, let ajustes = URL(string: UIApplication.openSettingsURLString) {
                Button("Abrir Ajustes") { abrirURL(ajustes) }
            }
            Button("Vale", role: .cancel) {}
        } message: { fallo in
            Text(fallo.mensaje)
        }
    }
}

extension View {
    func avisoFalloSesion() -> some View {
        modifier(AvisoFalloSesion())
    }
}
