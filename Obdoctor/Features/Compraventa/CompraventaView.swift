import Conocimiento
import Informes
import ObdNucleo
import ObdTransporte
import StoreKit
import SwiftUI

/// "Voy a comprar o vender un coche": leer, comparar con la documentación, mirar y sacar el informe.
struct CompraventaView: View {
    @Environment(SesionDiagnostico.self) private var sesion
    @Environment(Tienda.self) private var tienda
    @Environment(\.conocimiento) private var conocimiento
    @Environment(\.purchase) private var comprar

    @State private var puntos = (try? ReglasITV.cargar())?.puntos ?? []
    @State private var leida: LecturaParaInforme?
    /// La lectura por la que ya se ha gastado un informe: rehacerlo no gasta otro.
    @State private var pagadaEl: Date?
    @State private var vin = ""
    @State private var kilometros = ""
    @State private var respuestas: [String: RespuestaPunto] = [:]
    @State private var ocultarBastidor = false
    @State private var generado: InformeGenerado?
    @State private var guardados: [URL] = []
    @State private var comprando = false
    @State private var falloPDF = false

    private let archivo = ArchivoInformes()

    private var lectura: LecturaParaInforme? {
        leida.flatMap { sesion.sigueValiendo($0) ? $0 : nil }
    }

    var body: some View {
        List {
            SeccionesConexion()
            if sesion.estaConectada {
                seccionLeer
            }
            seccionDocumentacion
            seccionInforme
            seccionGuardados
        }
        .navigationTitle("Comprar o vender")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $generado) { informe in
            InformeView(generado: informe)
        }
        .onAppear { guardados = archivo.lista(.compraventa) }
        .alert("No se ha podido crear el PDF", isPresented: $falloPDF) {
            Button("Vale", role: .cancel) {}
        } message: {
            Text("No se ha gastado ningún informe.")
        }
        .avisoTienda()
    }

    private var seccionLeer: some View {
        Section {
            if sesion.estaHablandoConElCoche {
                FilaEnCurso(texto: "Leyendo el coche…")
            } else {
                Button(lectura == nil ? "Leer el coche" : "Volver a leer", systemImage: "magnifyingglass") {
                    Task {
                        guard let nueva = await sesion.leerParaInforme() else { return }
                        leida = nueva
                    }
                }
                .font(.headline)
            }
            if let lectura {
                Label("Coche leído", systemImage: "checkmark.circle")
                if let estado = lectura.resultado.estado {
                    EstadoTestigo(encendido: estado.testigoEncendido)
                }
                LabeledContent("Códigos") { Text(lectura.resultado.codigosPresentes.count, format: .number) }
            }
        } footer: {
            Text("Mejor con el motor frío y el contacto puesto. Un coche ya caliente puede ocultar problemas de arranque.")
        }
    }

    private var seccionDocumentacion: some View {
        Section {
            TextField("Bastidor de la documentación", text: $vin)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .font(.body.monospaced())
                .privacySensitive()
            TextField("Kilómetros del cuadro", text: $kilometros)
                .keyboardType(.numberPad)
            NavigationLink {
                RevisionVisualView(puntos: puntos, respuestas: $respuestas)
            } label: {
                LabeledContent {
                    Text("\(puntos.count { respuestas[$0.id] != nil }) de \(puntos.count)")
                } label: {
                    Label("Revisión visual", systemImage: "eye")
                }
            }
        } header: {
            Text("Mira el coche y sus papeles")
        }
    }

    private var seccionInforme: some View {
        Section {
            Toggle("Ocultar el bastidor en el PDF (para un anuncio)", isOn: $ocultarBastidor)
            if lectura == nil {
                Text("Lee el coche para poder hacer el informe.")
                    .foregroundStyle(.secondary)
            } else if puedeGenerar {
                Button("Hacer el informe", systemImage: "doc.text.magnifyingglass", action: generar)
                    .font(.headline)
                    .disabled(conocimiento == nil)
            } else if let producto = tienda.informe {
                Button {
                    pagar(producto)
                } label: {
                    LabeledContent {
                        Text(verbatim: producto.displayPrice)
                    } label: {
                        Label("Comprar un informe", systemImage: "cart")
                    }
                }
                .disabled(comprando)
                if !tienda.proComprado {
                    NavigationLink("Con Pro cuesta la mitad") { ProView() }
                }
            } else {
                Text("Las compras no están disponibles ahora mismo.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Informe")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Compara el bastidor y los kilómetros, busca borrados recientes de códigos y lo junta todo en un PDF.")
                if !Tienda.todoIncluido, tienda.informes > 0 {
                    Text("Informes disponibles: \(tienda.informes).")
                }
            }
        }
    }

    private var seccionGuardados: some View {
        Section {
            ForEach(guardados, id: \.self) { url in
                ShareLink(item: url) {
                    Label(url.deletingPathExtension().lastPathComponent, systemImage: "doc.richtext")
                }
            }
            .onDelete { posiciones in
                for posicion in posiciones { archivo.borrar(guardados[posicion]) }
                guardados = archivo.lista(.compraventa)
            }
        } header: {
            if !guardados.isEmpty { Text("Informes guardados") }
        }
    }

    private func pagar(_ producto: Product) {
        comprando = true
        Task {
            do {
                await tienda.terminar(try await comprar(producto))
            } catch {
                tienda.problema = .fallo
            }
            comprando = false
        }
    }

    private var puedeGenerar: Bool {
        guard let lectura else { return false }
        return lectura.esDemostracion || pagadaEl == lectura.fecha || tienda.puedeHacerInforme
    }

    private func generar() {
        // `generado` evita que un doble toque gaste o borre nada.
        guard generado == nil, let lectura, let conocimiento else { return }
        let datos = DatosCompraventa(
            vinDocumentos: vin,
            kilometrosCuadro: Int(kilometros.filter(\.isNumber)),
            tensionBateria: lectura.tensionBateria,
            respuestas: respuestas
        )
        let informe = InformeCompraventa(lectura: lectura.resultado, datos: datos, conocimiento: conocimiento, puntos: puntos)
        let redactor = RedactorInforme(conocimiento: conocimiento, ocultarBastidor: ocultarBastidor)
        let marca = lectura.esDemostracion ? String(localized: "EJEMPLO: datos de demostración") : nil
        let pdf: URL
        do {
            pdf = try archivo.guardar(GeneradorPDF.datos(redactor.bloques(informe, fecha: Date()), marcaDeAgua: marca), tipo: .compraventa)
        } catch {
            falloPDF = true
            return
        }
        // Se cobra con el PDF ya guardado. El de ejemplo no gasta nada.
        if !lectura.esDemostracion, pagadaEl != lectura.fecha {
            guard tienda.usarInforme() else {
                archivo.borrar(pdf)
                return
            }
            pagadaEl = lectura.fecha
        }
        guardados = archivo.lista(.compraventa)
        generado = InformeGenerado(informe: informe, redactor: redactor, pdf: pdf)
    }
}

/// Un informe recién hecho, para enseñarlo.
struct InformeGenerado: Identifiable, Hashable {
    let id = UUID()
    let informe: InformeCompraventa
    let redactor: RedactorInforme
    let pdf: URL

    static func == (a: InformeGenerado, b: InformeGenerado) -> Bool { a.id == b.id }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

private struct InformeView: View {
    let generado: InformeGenerado

    var body: some View {
        List {
            Section {
                ShareLink(item: generado.pdf) {
                    Label("Compartir el PDF", systemImage: "square.and.arrow.up")
                }
                .font(.headline)
            }
            Section {
                ForEach(Array(generado.informe.senales.enumerated()), id: \.offset) { _, senal in
                    let texto = generado.redactor.texto(senal)
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: texto.titulo).font(.headline)
                            ForEach(texto.detalles, id: \.self) {
                                Text(verbatim: $0).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    } icon: {
                        Image(systemName: senal.nivel.icono)
                            .foregroundStyle(senal.nivel.color)
                            .accessibilityLabel(Text(verbatim: senal.nivel.etiqueta))
                    }
                    .accessibilityElement(children: .combine)
                }
            } footer: {
                Text("Refleja lo que el coche contestó en ese momento. No sustituye la revisión de un taller ni garantiza el estado del vehículo.")
            }
        }
        .navigationTitle("Informe")
        .navigationBarTitleDisplayMode(.inline)
    }
}
