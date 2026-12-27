import Conocimiento
import Garaje
import SwiftUI

/// Alta y edición de un coche. Solo el nombre es obligatorio.
struct CocheEditorView: View {
    /// Nil para uno nuevo.
    let coche: Coche?

    @Environment(GarajeModelo.self) private var modelo
    @Environment(Tienda.self) private var tienda
    @Environment(\.dismiss) private var cerrar
    @AppStorage(Avisos.claveActivados) private var avisos = false

    @State private var borrador = Coche(nombre: "")
    @State private var vin = ""
    @State private var kilometros = ""
    @State private var cargado = false
    @State private var permisoDenegado = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nombre, por ejemplo El Ibiza", text: $borrador.nombre)
                        .accessibilityLabel("Nombre del coche")
                    Picker("Tipo", selection: $borrador.categoria) {
                        ForEach(CategoriaVehiculo.allCases, id: \.self) { Text($0.nombre).tag($0) }
                    }
                    Picker("Combustible", selection: $borrador.combustible) {
                        ForEach(Combustible.allCases, id: \.self) { Text($0.nombre).tag($0) }
                    }
                }

                Section {
                    FechaOpcional(titulo: "Caducidad de la ITV", fecha: $borrador.itvCaduca, alActivar: Date())
                    FechaOpcional(
                        titulo: "Primera matriculación",
                        fecha: $borrador.matriculacion,
                        alActivar: Calendar.current.date(byAdding: .year, value: -8, to: Date()) ?? Date()
                    )
                    Toggle("Avisarme antes de la ITV", isOn: $avisos)
                        .onChange(of: avisos) { _, activado in
                            guard activado else { return }
                            Task {
                                if await Avisos.pedirPermiso() {
                                    await Avisos.reprogramar(garaje: modelo.garaje, pro: tienda.esPro)
                                } else {
                                    avisos = false
                                    permisoDenegado = true
                                }
                            }
                        }
                } header: {
                    Text("ITV")
                } footer: {
                    if permisoDenegado {
                        Text("Las notificaciones están desactivadas. Actívalas en Ajustes, Notificaciones, Obdoctor.")
                    } else {
                        Text("La fecha buena es la de la tarjeta ITV. Si no la pones, se calcula con la antigüedad.")
                    }
                }

                Section {
                    TextField("Kilómetros", text: $kilometros)
                        .keyboardType(.numberPad)
                    TextField("Número de bastidor (opcional)", text: $vin)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                        .privacySensitive()
                } footer: {
                    Text("El bastidor sirve para reconocer el coche al leerlo. Se guarda solo en este iPhone.")
                }
            }
            .navigationTitle(coche == nil ? "Añadir coche" : "Editar coche")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { cerrar() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: guardar)
                        .disabled(borrador.nombre.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear(perform: rellenar)
            .avisoGaraje()
        }
    }

    private func rellenar() {
        guard !cargado else { return }
        cargado = true
        guard let coche else { return }
        borrador = coche
        vin = coche.vin ?? ""
        kilometros = coche.kilometros.map(String.init) ?? ""
    }

    private func guardar() {
        var nuevo = borrador
        nuevo.vin = Garaje.normalizarVIN(vin)
        nuevo.kilometros = Int(kilometros.filter(\.isNumber))
        let limite = tienda.esPro ? Garaje.cochesPro : Garaje.cochesGratis
        let guardado = modelo.cambiar { garaje in
            if coche == nil {
                try garaje.anadir(nuevo, limite: limite)
            } else {
                // Las lecturas y los recordatorios pueden haber cambiado mientras se editaba.
                if let actual = garaje.coche(nuevo.id) {
                    nuevo.escaneos = actual.escaneos
                    nuevo.recordatorios = actual.recordatorios
                }
                try garaje.actualizar(nuevo)
            }
        }
        if guardado { cerrar() }
    }
}

/// Una fecha que se puede dejar sin poner.
struct FechaOpcional: View {
    let titulo: LocalizedStringKey
    @Binding var fecha: Date?
    let alActivar: Date

    var body: some View {
        Toggle(titulo, isOn: Binding(
            get: { fecha != nil },
            set: { fecha = $0 ? (fecha ?? alActivar) : nil }
        ))
        if let valor = fecha {
            DatePicker(titulo, selection: Binding(get: { valor }, set: { fecha = $0 }), displayedComponents: .date)
                .labelsHidden()
                .accessibilityLabel(titulo)
        }
    }
}
