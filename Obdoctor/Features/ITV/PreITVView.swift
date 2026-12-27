import Conocimiento
import Garaje
import ObdNucleo
import ObdTransporte
import SwiftUI

/// "Voy a pasar la ITV": lo que se ve por el adaptador y lo que se ve mirando el coche.
struct PreITVView: View {
    @Environment(SesionDiagnostico.self) private var sesion
    @Environment(GarajeModelo.self) private var garaje
    @Environment(Tienda.self) private var tienda

    @State private var reglas = try? ReglasITV.cargar()
    @State private var leida: LecturaParaInforme?
    @State private var pdf: URL?
    @State private var falloPDF = false
    /// Las respuestas se guardan: la revisión se puede dejar a medias.
    @AppStorage("itvRespuestas") private var respuestasGuardadas = Data()

    private var lectura: LecturaParaInforme? {
        leida.flatMap { sesion.sigueValiendo($0) ? $0 : nil }
    }

    private var esDemostracion: Bool { lectura?.esDemostracion == true }

    private var respuestas: Binding<[String: RespuestaPunto]> {
        Binding(
            get: {
                let guardada = try? JSONDecoder().decode(RevisionVisualGuardada.self, from: respuestasGuardadas)
                return guardada?.vigentes(coche: garaje.garaje.activo?.id, hoy: Date()) ?? [:]
            },
            set: {
                let nueva = RevisionVisualGuardada(coche: garaje.garaje.activo?.id, fecha: Date(), respuestas: $0)
                respuestasGuardadas = (try? JSONEncoder().encode(nueva)) ?? Data()
                pdf = nil
            }
        )
    }

    var body: some View {
        List {
            if let coche = garaje.garaje.activo {
                Section {
                    FilaCoche(coche: coche)
                }
            }
            if let reglas {
                SeccionesConexion()
                if sesion.estaConectada {
                    seccionLeer
                }
                seccionVisual(reglas)
                let revision = reglas.revisar(lectura: lectura?.resultado, respuestas: respuestas.wrappedValue)
                seccionResultado(revision, reglas)
            } else {
                Text("No se han podido cargar las reglas de la ITV.")
            }
        }
        .onChange(of: sesion.numeroConexion) { _, _ in pdf = nil }
        .navigationTitle("Antes de la ITV")
        .navigationBarTitleDisplayMode(.inline)
        .alert("No se ha podido crear el PDF", isPresented: $falloPDF) {
            Button("Vale", role: .cancel) {}
        }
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
                        pdf = nil
                    }
                }
                .font(.headline)
            }
        } footer: {
            Text("Con el contacto puesto. El testigo del motor tiene que encenderse al dar el contacto y apagarse al arrancar.")
        }
    }

    private func seccionVisual(_ reglas: ReglasITV) -> some View {
        Section {
            NavigationLink {
                RevisionVisualView(puntos: reglas.puntos, respuestas: respuestas)
            } label: {
                LabeledContent {
                    Text("\(reglas.puntos.count { respuestas.wrappedValue[$0.id] != nil }) de \(reglas.puntos.count)")
                } label: {
                    Label("Revisión visual", systemImage: "eye")
                }
            }
        } footer: {
            Text("Las respuestas son del coche activo y valen \(RevisionVisualGuardada.diasDeValidez) días.")
        }
    }

    @ViewBuilder
    private func seccionResultado(_ revision: RevisionPreITV, _ reglas: ReglasITV) -> some View {
        Section {
            Label {
                Text(verbatim: revision.resultado.titulo)
            } icon: {
                Image(systemName: revision.resultado.icono)
                    .foregroundStyle(revision.resultado.color)
                    .accessibilityHidden(true)
            }
            .font(.headline)
            .padding(.vertical, 4)
            if !revision.cocheLeido {
                Text("Falta leer el coche con el adaptador.")
            }
            if revision.puntosSinContestar > 0 {
                Text("Quedan \(revision.puntosSinContestar) preguntas de la revisión visual.")
            }
            if esDemostracion {
                Text("Estás viendo datos de demostración.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Resultado")
        }

        if !revision.hallazgos.isEmpty {
            Section("Lo que hemos visto") {
                ForEach(Array(revision.hallazgos.enumerated()), id: \.offset) { _, hallazgo in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: hallazgo.titulo)
                        Text(verbatim: hallazgo.origen)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }

        if lectura?.resultado.estado?.pendientes.isEmpty == false {
            Section("Cómo completar los autodiagnósticos") {
                SoloPro(titulo: "Ver el plan con Pro") {
                    Text("Conduce varios días con normalidad antes de ir: arranques con el motor frío, ciudad y también carretera a velocidad constante durante al menos 20 minutos.")
                    Text("No borres códigos ni desconectes la batería: se vuelve a empezar de cero.")
                    Text("Lee el coche otra vez antes de la cita.")
                }
            }
        }

        Section {
            SoloPro(titulo: "Guardar en PDF con Pro") {
                if let pdf {
                    ShareLink(item: pdf) {
                        Label("Compartir el PDF", systemImage: "square.and.arrow.up")
                    }
                } else {
                    Button("Crear PDF", systemImage: "doc.richtext") {
                        crearPDF(revision, reglas)
                    }
                }
            }
        } footer: {
            Text(verbatim: reglas.fuente.texto)
        }
    }

    private func crearPDF(_ revision: RevisionPreITV, _ reglas: ReglasITV) {
        var bloques = [
            BloquePDF(.titulo, String(localized: "Revisión antes de la ITV")),
            BloquePDF(.texto, Date().formatted(date: .long, time: .shortened)),
        ]
        // El nombre del coche activo solo si el bastidor leído no dice que es otro.
        if !esDemostracion, let coche = garaje.garaje.activo {
            let guardado = coche.vin.flatMap(Garaje.normalizarVIN)
            if guardado == nil || lectura?.resultado.vin == nil || guardado == lectura?.resultado.vin?.valor {
                bloques.append(BloquePDF(.texto, String(localized: "Coche: \(coche.nombre)")))
            }
        }
        bloques.append(BloquePDF(.apartado, revision.resultado.titulo))
        if !revision.cocheLeido {
            bloques.append(BloquePDF(.texto, String(localized: "Sin lectura del coche.")))
        }
        if revision.puntosSinContestar > 0 {
            bloques.append(BloquePDF(.texto, String(localized: "Preguntas sin contestar: \(revision.puntosSinContestar).")))
        }
        for hallazgo in revision.hallazgos {
            bloques.append(BloquePDF(.destacado, hallazgo.titulo))
            bloques.append(BloquePDF(.nota, hallazgo.origen))
        }
        bloques.append(BloquePDF(.nota, reglas.fuente.texto))
        let marca = esDemostracion ? String(localized: "EJEMPLO: datos de demostración") : nil
        do {
            pdf = try ArchivoInformes().guardar(GeneradorPDF.datos(bloques, marcaDeAgua: marca), tipo: .itv)
        } catch {
            falloPDF = true
        }
    }
}

#Preview {
    NavigationStack {
        PreITVView()
    }
    .environment(SesionDiagnostico())
    .environment(GarajeModelo())
    .environment(Tienda())
}
