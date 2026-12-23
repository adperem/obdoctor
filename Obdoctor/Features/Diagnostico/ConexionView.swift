import ObdNucleo
import ObdTransporte
import SimuladorELM
import SwiftUI

/// "Tengo un testigo encendido": conectar con el adaptador (o con el coche de demostración), leer el
/// coche y ver el resultado.
struct ConexionView: View {
    @Environment(SesionDiagnostico.self) private var sesion
    @State private var mostrarBorrado = false
    @State private var mostrarEnVivo = false

    var body: some View {
        List {
            switch sesion.fase {
            case .inactiva, .buscando:
                seccionConectar
            case .conectando:
                seccionConectando
            case .conectada, .escaneando, .borrando, .enVivo:
                seccionConectada
            }
            if let resultado = sesion.resultado {
                SeccionVeredicto(resultado: resultado)
                ResumenEscaneoSection(resultado: resultado)
            }
        }
        .navigationTitle("Testigo encendido")
        .navigationBarTitleDisplayMode(.inline)
        // Fuera de la lista: los botones desaparecen mientras se habla con el coche y la pantalla tiene que seguir abierta.
        .navigationDestination(isPresented: $mostrarBorrado) {
            BorradoView()
        }
        .navigationDestination(isPresented: $mostrarEnVivo) {
            EnVivoView()
        }
    }

    private var seccionConectar: some View {
        Group {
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
            HStack(spacing: 12) {
                ProgressView()
                Text("Conectando con el adaptador…")
            }
            .accessibilityElement(children: .combine)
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
            if sesion.estaHablandoConElCoche {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(sesion.fase == .borrando ? "Borrando los códigos…" : "Leyendo el coche…")
                }
                .accessibilityElement(children: .combine)
            } else {
                Button {
                    Task { await sesion.escanear() }
                } label: {
                    Label(sesion.resultado == nil ? "Leer el coche" : "Volver a leer", systemImage: "magnifyingglass")
                        .font(.headline)
                }
                Button {
                    mostrarEnVivo = true
                } label: {
                    Label("Ver datos en vivo", systemImage: "gauge.with.needle")
                }
                if let resultado = sesion.resultado, !resultado.codigosBorrables.isEmpty {
                    Button {
                        mostrarBorrado = true
                    } label: {
                        Label("Borrar códigos", systemImage: "eraser")
                    }
                }
            }
            Button("Desconectar", role: .destructive) {
                Task { await sesion.desconectar() }
            }
            .disabled(sesion.estaHablandoConElCoche)
        } header: {
            Text("Conectado")
        }
    }
}

/// Coches simulados que se pueden elegir sin adaptador. Todos con el contacto puesto y el motor parado,
/// para que se pueda recorrer también el borrado de códigos.
enum CocheDemostracion: String, CaseIterable, Identifiable {
    case gasolina
    case diesel
    case antiguo

    var id: String { rawValue }

    var nombre: LocalizedStringKey {
        switch self {
        case .gasolina: "Gasolina con el testigo encendido"
        case .diesel: "Diésel con el filtro de partículas"
        case .antiguo: "Gasolina de 2005"
        }
    }

    var coche: CocheSimulado {
        let enMarcha: CocheSimulado = switch self {
        case .gasolina: .gasolinaConP0420
        case .diesel: .dieselConFAP
        case .antiguo: .clasicoISO9141
        }
        return enMarcha.conMotorParado()
    }
}

#Preview {
    NavigationStack {
        ConexionView()
    }
    .environment(SesionDiagnostico())
}
