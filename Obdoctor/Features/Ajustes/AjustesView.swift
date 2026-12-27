import Garaje
import StoreKit
import SwiftUI

/// Pro, avisos, privacidad, borrado de los datos y licencias.
struct AjustesView: View {
    @Environment(GarajeModelo.self) private var modelo
    @Environment(Tienda.self) private var tienda
    @AppStorage(Avisos.claveActivados) private var avisos = false
    @AppStorage("itvRespuestas") private var respuestasITV = Data()

    @State private var permisoDenegado = false
    @State private var gestionandoSuscripcion = false
    @State private var confirmandoBorrado = false

    var body: some View {
        List {
            Section {
                NavigationLink {
                    ProView()
                } label: {
                    Label("Obdoctor Pro", systemImage: "star")
                }
                if tienda.proComprado {
                    Button("Gestionar la suscripción") { gestionandoSuscripcion = true }
                }
            } footer: {
                if Tienda.todoIncluido {
                    Text("Esta instalación lleva todo incluido, sin compras.")
                }
            }

            Section {
                Toggle("Avisos de la ITV y recordatorios", isOn: $avisos)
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
            } footer: {
                if permisoDenegado {
                    Text("Las notificaciones están desactivadas. Actívalas en Ajustes, Notificaciones, Obdoctor.")
                } else {
                    Text("Solo los que tú pides, a las 10:00.")
                }
            }

            Section("Privacidad") {
                Text("No hay cuenta ni servidor. Tus coches, lecturas e informes se quedan en este iPhone.")
                Text("La app no lleva analítica, publicidad ni rastreadores. Las preguntas al asistente las contesta el propio iPhone.")
                Button("Borrar todos mis datos", role: .destructive) { confirmandoBorrado = true }
                    .confirmationDialog("¿Borrar todos tus datos?", isPresented: $confirmandoBorrado, titleVisibility: .visible) {
                        Button("Borrar todo", role: .destructive, action: borrarTodo)
                        Button("Cancelar", role: .cancel) {}
                    } message: {
                        Text("Se borran los coches, las lecturas, los recordatorios y los informes. No se puede deshacer. Las compras se conservan.")
                    }
            }

            Section {
                NavigationLink {
                    LicenciasView()
                } label: {
                    Label("Licencias", systemImage: "doc.text")
                }
                LabeledContent("Versión") {
                    Text(verbatim: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                }
            }
        }
        .navigationTitle("Ajustes")
        .navigationBarTitleDisplayMode(.inline)
        .manageSubscriptionsSheet(isPresented: $gestionandoSuscripcion)
    }

    private func borrarTodo() {
        modelo.borrarTodo()
        ArchivoInformes().borrarTodo()
        try? FileManager.default.removeItem(at: URL.temporaryDirectory.appending(path: "datos-en-vivo.csv"))
        respuestasITV = Data()
    }
}

#Preview {
    NavigationStack {
        AjustesView()
    }
    .environment(GarajeModelo())
    .environment(Tienda())
}
