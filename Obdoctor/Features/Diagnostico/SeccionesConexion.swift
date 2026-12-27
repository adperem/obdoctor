import ObdTransporte
import SimuladorELM
import SwiftUI

/// Cómo conectar y, una vez conectado, con qué. La usan todas las pantallas que leen el coche.
struct SeccionesConexion: View {
    /// El coche de demostración no tiene sentido donde se valora un coche de verdad, como la batería.
    var permiteDemostracion = true

    @Environment(SesionDiagnostico.self) private var sesion

    var body: some View {
        switch sesion.fase {
        case .inactiva, .buscando:
            seccionConectar
        case .conectando:
            seccionConectando
        case .conectada, .escaneando, .borrando, .enVivo, .midiendo:
            seccionConectada
        }
    }

    @ViewBuilder
    private var seccionConectar: some View {
        Section {
            Label("Enchufa el adaptador en el conector OBD-II, debajo del volante, y pon el contacto.", systemImage: "powerplug")
                .padding(.vertical, 4)
        }
        Section("Conectar") {
            NavigationLink {
                BusquedaBluetoothView()
            } label: {
                Label("Adaptador Bluetooth", systemImage: "antenna.radiowaves.left.and.right")
            }
            NavigationLink {
                WiFiView()
            } label: {
                Label("Adaptador Wi-Fi", systemImage: "wifi")
            }
        }
        if permiteDemostracion {
            Section {
                Menu {
                    ForEach(CocheDemostracion.allCases) { coche in
                        Button(coche.nombre) {
                            Task { await sesion.conectar(canal: CanalSimulado(coche: coche.coche)) }
                        }
                    }
                } label: {
                    Label("Probar sin adaptador", systemImage: "car")
                }
            } footer: {
                Text("Un coche simulado, para ver cómo funciona la app antes de comprar un adaptador.")
            }
        }
    }

    private var seccionConectando: some View {
        Section {
            FilaEnCurso(texto: "Conectando con el adaptador…")
            Button("Cancelar", role: .cancel) {
                Task { await sesion.desconectar() }
            }
        } footer: {
            Text("La primera vez puede tardar unos segundos mientras busca el protocolo del coche.")
        }
    }

    private var seccionConectada: some View {
        Section {
            if let tipo = sesion.tipo {
                LabeledContent("Conexión") { Text(tipo.nombre) }
            }
            if let informacion = sesion.informacion {
                LabeledContent("Adaptador") { Text(verbatim: informacion.version) }
                LabeledContent("Protocolo") { Text(informacion.protocolo.nombre) }
                if let tension = informacion.tensionBateria {
                    LabeledContent("Batería") {
                        Text("\(tension, format: .number.precision(.fractionLength(1))) V")
                    }
                }
            }
            Button("Desconectar", role: .destructive) {
                Task { await sesion.desconectar() }
            }
            .disabled(sesion.estaHablandoConElCoche)
        } header: {
            Text("Conectado")
        } footer: {
            if sesion.tipo != .demo {
                Text("Al terminar, desenchufa el adaptador: cualquiera cerca podría conectarse a él y gasta batería.")
            }
        }
    }
}

/// Una rueda girando con lo que se está haciendo, leída como un solo elemento.
struct FilaEnCurso: View {
    let texto: LocalizedStringKey

    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
            Text(texto)
        }
        .accessibilityElement(children: .combine)
    }
}
