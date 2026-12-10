import ObdTransporte
import SwiftUI

/// Busca adaptadores Bluetooth LE y conecta con el que elija el usuario. Al abrir esta pantalla iOS pide
/// el permiso de Bluetooth la primera vez: por eso la búsqueda empieza aquí y no al arrancar la app.
struct BusquedaBluetoothView: View {
    @Environment(SesionDiagnostico.self) private var sesion
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        List {
            Section {
                if sesion.adaptadores.isEmpty {
                    HStack(spacing: 12) {
                        if sesion.fase == .buscando { ProgressView() }
                        Text(sesion.fase == .buscando ? "Buscando adaptadores…" : "No hay adaptadores a la vista.")
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                ForEach(sesion.adaptadores) { adaptador in
                    Button {
                        Task { await sesion.conectarBluetooth(adaptador.id) }
                    } label: {
                        FilaAdaptador(adaptador: adaptador)
                    }
                    .disabled(sesion.fase == .conectando)
                }
            } header: {
                Text("Adaptadores cerca")
            } footer: {
                Text("Si hay varios, el del coche suele ser el primero: es el que tiene mejor señal.")
            }

            if sesion.fase == .conectando {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Conectando…")
                    }
                    .accessibilityElement(children: .combine)
                }
            } else if sesion.fase == .inactiva {
                Section {
                    Button("Buscar otra vez") { sesion.buscarAdaptadores() }
                }
            }

            Section("¿No aparece?") {
                Text("Comprueba que el adaptador está enchufado y con la luz encendida.")
                Text("Solo funcionan los adaptadores Bluetooth LE. Los de Bluetooth clásico no se pueden usar con el iPhone: es una limitación de iOS.")
                Text("No lo emparejes desde los ajustes de Bluetooth del iPhone: se conecta desde aquí.")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .navigationTitle("Bluetooth")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { sesion.buscarAdaptadores() }
        .onDisappear { sesion.detenerBusqueda() }
        .onChange(of: sesion.fase) { _, fase in
            if fase == .conectada { cerrar() }
        }
    }
}

private struct FilaAdaptador: View {
    let adaptador: AdaptadorEncontrado

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                if let nombre = adaptador.nombre, !nombre.isEmpty {
                    Text(verbatim: nombre).font(.body)
                } else {
                    Text("Adaptador sin nombre").font(.body)
                }
                Text(senal).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }

    /// La señal con palabras, no solo con un icono.
    private var senal: LocalizedStringKey {
        switch adaptador.intensidad {
        case (-60)...: "Señal fuerte"
        case (-80)..<(-60): "Señal media"
        default: "Señal débil"
        }
    }
}
