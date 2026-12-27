import Charts
import ObdNucleo
import ObdTransporte
import SwiftUI

/// Datos en vivo con el coche parado. Si se mueve, la pantalla solo pide aparcar: no hay nada que mirar conduciendo.
struct EnVivoView: View {
    @Environment(SesionDiagnostico.self) private var sesion
    @Environment(\.scenePhase) private var faseEscena
    /// La lectura ha terminado sola, por un fallo. El aviso lo da la raíz de la app.
    @State private var parada = false
    @State private var reintentos = 0
    /// Lo leído desde que se abrió la pantalla, para las gráficas y para exportarlo.
    @State private var muestras: [MuestraEnVivo] = []
    @State private var exportado: URL?

    private static let maximoMuestras = 600

    var body: some View {
        // Un contenedor fijo: con un Group, cada cambio de rama podría reiniciar la tarea de abajo.
        ZStack {
            if !sesion.estaConectada {
                ContentUnavailableView {
                    Label("Sin conexión", systemImage: "powerplug")
                } description: {
                    Text("Vuelve a conectar con el adaptador para ver los datos en vivo.")
                }
            } else if parada {
                ContentUnavailableView {
                    Label("No se han podido leer los datos", systemImage: "exclamationmark.triangle")
                } actions: {
                    Button("Volver a intentarlo") { reintentos += 1 }
                }
            } else if let lectura = sesion.lecturaEnVivo {
                if lectura.enMovimiento {
                    ContentUnavailableView {
                        Label("Aparca para ver los datos", systemImage: "parkingsign.circle")
                    } description: {
                        Text("El coche se está moviendo.")
                    }
                } else {
                    datos(lectura)
                }
            } else {
                ProgressView("Leyendo el coche…")
            }
        }
        .navigationTitle("Datos en vivo")
        .navigationBarTitleDisplayMode(.inline)
        // Con el iPhone bloqueado o la app detrás no se lee: gastaría batería para nadie.
        .task(id: Turno(activa: faseEscena == .active, reintento: reintentos)) {
            guard faseEscena == .active else { return }
            parada = false
            await sesion.seguirEnVivo()
            if !Task.isCancelled { parada = true }
        }
        .onChange(of: sesion.numeroLecturas) { _, _ in anotar() }
    }

    private func anotar() {
        guard let lectura = sesion.lecturaEnVivo, !lectura.enMovimiento else { return }
        muestras.append(MuestraEnVivo(id: sesion.numeroLecturas, hora: Date(), lectura: lectura))
        if muestras.count > Self.maximoMuestras {
            muestras.removeFirst(muestras.count - Self.maximoMuestras)
        }
    }

    private func datos(_ lectura: LecturaEnVivo) -> some View {
        List {
            Section {
                if lectura.motor.estaVacia && lectura.tension == nil {
                    Text("Este coche no da datos en vivo.")
                        .foregroundStyle(.secondary)
                }
                FilasLecturaMotor(lectura: lectura.motor)
                    .accessibilityAddTraits(.updatesFrequently)
                if let tension = lectura.tension {
                    LabeledContent("Tensión de la batería") {
                        Text("\(tension, format: .number.precision(.fractionLength(1))) V")
                    }
                    .accessibilityAddTraits(.updatesFrequently)
                }
            } footer: {
                Text("Míralos con el coche aparcado. Si arrancas el motor, que sea al aire libre o con buena ventilación.")
            }
            Section("Gráficas") {
                SoloPro(titulo: "Ver gráficas y exportar con Pro") {
                    Grafica(titulo: "Revoluciones", muestras: muestras) { $0.lectura.motor.revoluciones }
                    Grafica(titulo: "Tensión (V)", muestras: muestras) { $0.lectura.tension }
                    if let exportado {
                        ShareLink(item: exportado) {
                            Label("Compartir el archivo CSV", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button("Exportar a CSV", systemImage: "tablecells") { exportar() }
                        .disabled(muestras.isEmpty)
                }
            }
        }
        .monospacedDigit()
    }

    private func exportar() {
        var lineas = ["hora;velocidad_kmh;rpm;temperatura_c;carga_pct;tension_v"]
        func numero(_ valor: Double?) -> String {
            valor.map { $0.formatted(.number.grouping(.never).precision(.fractionLength(0...2))) } ?? ""
        }
        for muestra in muestras {
            let motor = muestra.lectura.motor
            lineas.append([
                muestra.hora.formatted(.iso8601),
                motor.velocidad.map(String.init) ?? "",
                numero(motor.revoluciones),
                motor.temperatura.map(String.init) ?? "",
                numero(motor.carga),
                numero(muestra.lectura.tension),
            ].joined(separator: ";"))
        }
        let archivo = URL.temporaryDirectory.appending(path: "datos-en-vivo.csv")
        do {
            try Data(lineas.joined(separator: "\r\n").utf8).write(to: archivo, options: [.atomic, .completeFileProtection])
            exportado = archivo
        } catch {
            exportado = nil
        }
    }
}

private struct MuestraEnVivo: Identifiable {
    let id: Int
    let hora: Date
    let lectura: LecturaEnVivo
}

private struct Grafica: View {
    let titulo: LocalizedStringKey
    let muestras: [MuestraEnVivo]
    let valor: (MuestraEnVivo) -> Double?

    var body: some View {
        VStack(alignment: .leading) {
            Text(titulo).font(.subheadline)
            Chart(muestras) { muestra in
                if let y = valor(muestra) {
                    LineMark(x: .value("Hora", muestra.hora), y: .value("Valor", y))
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 140)
        }
    }
}

/// Cuándo hay que empezar a leer de nuevo.
private struct Turno: Equatable {
    let activa: Bool
    let reintento: Int
}

#Preview {
    NavigationStack {
        EnVivoView()
    }
    .environment(SesionDiagnostico())
}
