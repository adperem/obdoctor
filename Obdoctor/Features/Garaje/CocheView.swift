import Conocimiento
import Garaje
import ObdNucleo
import SwiftUI

/// Un coche: su ITV, su historial de lecturas y sus recordatorios.
struct CocheView: View {
    let id: UUID

    @Environment(GarajeModelo.self) private var modelo
    @Environment(\.dismiss) private var cerrar
    @State private var editando = false
    @State private var nuevoRecordatorio = false
    @State private var confirmandoBorrado = false

    var body: some View {
        List {
            if let coche = modelo.garaje.coche(id) {
                contenido(coche)
            }
        }
        .navigationTitle(Text(verbatim: modelo.garaje.coche(id)?.nombre ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Editar") { editando = true }
        }
        .sheet(isPresented: $editando) {
            CocheEditorView(coche: modelo.garaje.coche(id))
        }
        .sheet(isPresented: $nuevoRecordatorio) {
            RecordatorioEditorView(cocheId: id)
        }
    }

    @ViewBuilder
    private func contenido(_ coche: Coche) -> some View {
        Section {
            TextoITV(coche: coche)
            LabeledContent("Combustible") { Text(coche.combustible.nombre) }
            if let kilometros = coche.kilometros {
                LabeledContent("Kilómetros") { Text(kilometros, format: .number) }
            }
            if let vin = coche.vin {
                LabeledContent("Bastidor") {
                    Text(verbatim: vin)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                        .privacySensitive()
                }
            }
            if modelo.garaje.activo?.id != coche.id {
                Button("Usar como coche activo") {
                    modelo.cambiar { $0.activar(coche.id) }
                }
            }
        }

        Section("Lecturas guardadas") {
            if coche.escaneos.isEmpty {
                Text("Cuando leas el coche podrás guardar el resultado aquí.")
                    .foregroundStyle(.secondary)
            }
            ForEach(coche.escaneos) { escaneo in
                NavigationLink {
                    EscaneoGuardadoView(coche: coche, escaneo: escaneo)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: escaneo.fecha.formatted(date: .abbreviated, time: .shortened))
                        Text(escaneo.codigos.isEmpty ? String(localized: "Sin códigos") : escaneo.codigos.formatted(.list(type: .and)))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }

        Section("Recordatorios") {
            SoloPro(titulo: "Recordatorios con Pro") {
                ForEach(coche.recordatorios) { recordatorio in
                    FilaRecordatorio(recordatorio: recordatorio, kilometrosActuales: coche.kilometros)
                }
                .onDelete { posiciones in
                    var nuevo = coche
                    nuevo.recordatorios.remove(atOffsets: posiciones)
                    modelo.cambiar { try $0.actualizar(nuevo) }
                }
                Button("Añadir recordatorio", systemImage: "plus") { nuevoRecordatorio = true }
            }
        }

        Section {
            Button("Borrar este coche", role: .destructive) { confirmandoBorrado = true }
                .confirmationDialog("¿Borrar este coche?", isPresented: $confirmandoBorrado, titleVisibility: .visible) {
                    Button("Borrar coche", role: .destructive) {
                        if modelo.cambiar({ $0.eliminar(coche.id) }) { cerrar() }
                    }
                    Button("Cancelar", role: .cancel) {}
                } message: {
                    Text("Se borran también sus lecturas y recordatorios. No se puede deshacer.")
                }
        }
    }
}

private struct FilaRecordatorio: View {
    let recordatorio: Recordatorio
    let kilometrosActuales: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: recordatorio.nota.isEmpty ? recordatorio.tipo.nombre : "\(recordatorio.tipo.nombre): \(recordatorio.nota)")
            if let fecha = recordatorio.fecha {
                Text("El \(fecha.formatted(date: .abbreviated, time: .omitted))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let kilometros = recordatorio.kilometros {
                Group {
                    if let actuales = kilometrosActuales, actuales >= kilometros {
                        Label("Ya toca: \(kilometros) km", systemImage: "exclamationmark.triangle")
                    } else {
                        Text("A los \(kilometros) km")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct RecordatorioEditorView: View {
    let cocheId: UUID

    @Environment(GarajeModelo.self) private var modelo
    @Environment(\.dismiss) private var cerrar
    @AppStorage(Avisos.claveActivados) private var avisos = false

    @State private var tipo = TipoRecordatorio.aceite
    @State private var nota = ""
    @State private var fecha: Date? = Calendar.current.date(byAdding: .year, value: 1, to: Date())
    @State private var kilometros = ""

    private var recordatorio: Recordatorio {
        Recordatorio(tipo: tipo, nota: nota, fecha: fecha, kilometros: Int(kilometros.filter(\.isNumber)))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Tipo", selection: $tipo) {
                        ForEach(TipoRecordatorio.allCases, id: \.self) { Text(verbatim: $0.nombre).tag($0) }
                    }
                    TextField("Nota (opcional)", text: $nota)
                }
                Section {
                    FechaOpcional(titulo: "Por fecha", fecha: $fecha, alActivar: Date())
                    TextField("O a los kilómetros", text: $kilometros)
                        .keyboardType(.numberPad)
                } footer: {
                    Text("Las notificaciones llegan por fecha. Los de kilómetros se ven aquí cuando actualizas los del coche.")
                }
            }
            .navigationTitle("Recordatorio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { cerrar() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: guardar)
                        .disabled(!recordatorio.estaCompleto)
                }
            }
        }
    }

    private func guardar() {
        guard var coche = modelo.garaje.coche(cocheId) else { return }
        coche.recordatorios.append(recordatorio)
        guard modelo.cambiar({ try $0.actualizar(coche) }) else { return }
        // El permiso se pide con el primer recordatorio, no antes.
        if recordatorio.fecha != nil, !avisos {
            Task {
                avisos = await Avisos.pedirPermiso()
                await Avisos.reprogramar(garaje: modelo.garaje, pro: true)
            }
        }
        cerrar()
    }
}

/// Lo que dio una lectura guardada, con lo que ya había salido antes.
struct EscaneoGuardadoView: View {
    let coche: Coche
    let escaneo: EscaneoGuardado

    @Environment(\.conocimiento) private var conocimiento

    var body: some View {
        List {
            Section {
                LabeledContent("Fecha") {
                    Text(verbatim: escaneo.fecha.formatted(date: .long, time: .shortened))
                }
                if let testigo = escaneo.testigo {
                    EstadoTestigo(encendido: testigo)
                }
                if let kilometros = escaneo.kilometrosDesdeBorrado {
                    LabeledContent("Desde el último borrado") { Text("\(kilometros) km") }
                }
                if let kilometros = escaneo.kilometrosConTestigo, kilometros > 0 {
                    LabeledContent("Con el testigo encendido") { Text("\(kilometros) km") }
                }
            }
            seccion("Códigos guardados", escaneo.almacenados)
            seccion("Códigos pendientes", escaneo.pendientes)
            seccion("Códigos permanentes", escaneo.permanentes)
            if !escaneo.monitoresSinCompletar.isEmpty {
                Section("Autodiagnósticos sin completar") {
                    ForEach(escaneo.monitoresSinCompletar.compactMap(Monitor.init(rawValue:)), id: \.self) {
                        Text($0.nombre)
                    }
                }
            }
        }
        .navigationTitle("Lectura guardada")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func seccion(_ titulo: LocalizedStringKey, _ codigos: [String]) -> some View {
        if !codigos.isEmpty {
            Section(titulo) {
                ForEach(codigos, id: \.self) { codigo in
                    NavigationLink {
                        FichaView(codigo: codigo)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: codigo).font(.headline.monospaced())
                            if let explicacion = conocimiento?.explicacion(de: codigo) {
                                TituloExplicacion(explicacion: explicacion)
                            }
                            if let antes = anterior(codigo) {
                                Label("Ya salió el \(antes.formatted(date: .abbreviated, time: .omitted))", systemImage: "arrow.counterclockwise")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    /// La última vez antes de esta lectura.
    private func anterior(_ codigo: String) -> Date? {
        coche.escaneos
            .filter { $0.fecha < escaneo.fecha && $0.codigos.contains(codigo) }
            .map(\.fecha)
            .max()
    }
}
