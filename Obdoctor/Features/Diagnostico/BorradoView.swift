import Conocimiento
import ObdNucleo
import ObdTransporte
import SwiftUI

/// Borrar los códigos (servicio 04): qué se va a borrar, qué se pierde y una confirmación explícita.
/// La `ConfirmacionBorrado` se crea al aceptar, con los códigos que hay en pantalla. Que el coche está
/// parado lo comprueba `Escaner`; solo se pregunta al usuario si faltan las revoluciones o la velocidad.
struct BorradoView: View {
    @Environment(SesionDiagnostico.self) private var sesion
    @Environment(\.dismiss) private var cerrar

    @State private var preguntarSiEstaParado = false
    @State private var parado = false
    @State private var confirmando = false
    @State private var borrado = false

    private var codigos: [CodigoAveria] { sesion.resultado?.codigosBorrables ?? [] }

    var body: some View {
        List {
            if sesion.estaHablandoConElCoche {
                seccionEnCurso
            } else if borrado {
                DesenlaceBorradoSection(resultado: sesion.resultado) { cerrar() }
            } else if codigos.isEmpty {
                Section {
                    Text("No hay códigos que borrar.")
                        .foregroundStyle(.secondary)
                }
            } else {
                seccionCodigos
                seccionAvisos
                seccionBorrar
            }
        }
        .navigationTitle("Borrar códigos")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var seccionEnCurso: some View {
        Section {
            HStack(spacing: 12) {
                ProgressView()
                Text(sesion.fase == .borrando ? "Borrando los códigos…" : "Volviendo a leer el coche…")
            }
            .accessibilityElement(children: .combine)
        } footer: {
            Text("No quites el contacto ni desenchufes el adaptador.")
        }
    }

    private var seccionCodigos: some View {
        Section("Se van a borrar") {
            ForEach(codigos, id: \.self) { codigo in
                FilaCodigoBorrable(codigo: codigo)
            }
        }
    }

    private var seccionAvisos: some View {
        Section("Antes de borrar") {
            Label("Borrar no arregla la avería. Si sigue ahí, el testigo volverá a encenderse.", systemImage: "wrench.and.screwdriver")
            Label("Se pierden los datos que el coche guardó al fallar, y al taller le ayudan. Apunta los códigos antes.", systemImage: "doc.text.magnifyingglass")
            Label("Los autodiagnósticos empiezan de cero y tardan unos días en completarse.", systemImage: "arrow.counterclockwise")
            Label("La ITV puede detectar un borrado reciente. No lo hagas justo antes de ir.", systemImage: "checklist")
        }
    }

    private var seccionBorrar: some View {
        Section {
            if preguntarSiEstaParado {
                Toggle("El coche está quieto y el motor parado", isOn: $parado)
            }
            Button("Borrar códigos", role: .destructive) {
                confirmando = true
            }
            .font(.headline)
            .disabled(sesion.fase != .conectada || (preguntarSiEstaParado && !parado))
            .confirmationDialog("¿Borrar los códigos?", isPresented: $confirmando, titleVisibility: .visible) {
                Button("Borrar códigos", role: .destructive) {
                    borrar()
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("No se puede deshacer.")
            }
        } footer: {
            if sesion.fase == .conectada {
                Text("Con el coche aparcado, para el motor y deja el contacto puesto.")
            } else {
                Text("Vuelve a conectar con el adaptador para borrar los códigos.")
            }
        }
    }

    private func borrar() {
        let confirmacion = ConfirmacionBorrado(
            momento: Date(),
            codigosMostrados: codigos,
            paradoConfirmado: preguntarSiEstaParado && parado
        )
        Task {
            borrado = await sesion.borrarCodigos(confirmacion)
            // Vale para un solo intento: el motor puede arrancar entre uno y otro.
            parado = false
            if sesion.fallo == .paradaSinComprobar {
                preguntarSiEstaParado = true
            }
        }
    }
}

private struct FilaCodigoBorrable: View {
    @Environment(\.conocimiento) private var conocimiento
    let codigo: CodigoAveria

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: codigo.texto)
                .font(.headline.monospaced())
            if let explicacion = conocimiento?.explicacion(de: codigo) {
                TituloExplicacion(explicacion: explicacion)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Qué ha pasado, según la lectura posterior al borrado. Nil si esa lectura ha fallado.
private struct DesenlaceBorradoSection: View {
    let resultado: ResultadoEscaneo?
    let alTerminar: () -> Void

    private var hayPermanentes: Bool {
        resultado?.permanentes?.contains { !$0.codigos.isEmpty } ?? false
    }

    var body: some View {
        Section {
            if let resultado {
                if resultado.codigosBorrables.isEmpty {
                    Label {
                        Text("Códigos borrados")
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                    .font(.headline)
                    Text("Si el testigo vuelve a encenderse, la avería sigue ahí. Vuelve a leer el coche.")
                } else {
                    Label {
                        Text("Siguen saliendo códigos")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    .font(.headline)
                    Text("El coche ha aceptado el borrado, pero al volver a leerlo hay códigos. Lo más probable es que la avería siga ahí.")
                    ForEach(resultado.codigosBorrables, id: \.self) { codigo in
                        FilaCodigoBorrable(codigo: codigo)
                    }
                }
                if hayPermanentes {
                    Text("Los códigos permanentes no se borran con un lector: desaparecen solos cuando el coche comprueba que la avería está arreglada.")
                }
            } else {
                Text("El coche ha confirmado el borrado, pero no he podido volver a leerlo. Léelo otra vez para comprobarlo.")
            }
            Button("Listo", action: alTerminar)
                .font(.headline)
        }
    }
}

#Preview {
    NavigationStack {
        BorradoView()
    }
    .environment(SesionDiagnostico())
}
