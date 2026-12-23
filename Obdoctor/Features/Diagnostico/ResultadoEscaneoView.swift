import Conocimiento
import ObdNucleo
import SwiftUI

/// Resumen del último escaneo, dentro de la pantalla de conexión, con acceso al detalle.
struct ResumenEscaneoSection: View {
    let resultado: ResultadoEscaneo

    var body: some View {
        Section {
            if let estado = resultado.estado {
                EstadoTestigo(encendido: estado.testigoEncendido)
            }
            LabeledContent("Códigos guardados") {
                Text(resultado.almacenados.reduce(0) { $0 + $1.codigos.count }, format: .number)
            }
            NavigationLink {
                ResultadoEscaneoView(resultado: resultado)
            } label: {
                Text("Ver el detalle")
            }
        } header: {
            Text("Última lectura")
        }
    }
}

/// El testigo siempre con texto, nunca solo con color.
struct EstadoTestigo: View {
    let encendido: Bool

    var body: some View {
        Label {
            Text(encendido ? "Testigo del motor encendido" : "Testigo del motor apagado")
        } icon: {
            Image(systemName: encendido ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(encendido ? .orange : .green)
        }
    }
}

struct ResultadoEscaneoView: View {
    let resultado: ResultadoEscaneo

    var body: some View {
        List {
            SeccionVeredicto(resultado: resultado)

            if let estado = resultado.estado {
                Section {
                    EstadoTestigo(encendido: estado.testigoEncendido)
                }
            }

            SeccionCodigos(
                titulo: "Códigos guardados",
                explicacion: "Son las averías que han encendido o pueden encender el testigo.",
                vacio: "No hay códigos guardados.",
                grupos: resultado.almacenados
            )
            SeccionCodigos(
                titulo: "Códigos pendientes",
                explicacion: "El coche ha visto un fallo una vez. Si se repite, pasará a guardado.",
                vacio: "No hay códigos pendientes.",
                grupos: resultado.pendientes
            )
            if let permanentes = resultado.permanentes {
                SeccionCodigos(
                    titulo: "Códigos permanentes",
                    explicacion: "No se borran con un lector: desaparecen solos cuando el coche comprueba que la avería está arreglada.",
                    vacio: "No hay códigos permanentes.",
                    grupos: permanentes
                )
            }

            if let congelados = resultado.congelados, !congelados.lectura.estaVacia {
                Section {
                    FilasLecturaMotor(lectura: congelados.lectura)
                } header: {
                    Text("Cuando falló")
                } footer: {
                    Text("Lo que el coche apuntó al registrar \(congelados.codigo.texto). Al taller le ayuda a encontrar la avería.")
                }
            }

            if let estado = resultado.estado, !estado.monitores.isEmpty {
                Section {
                    ForEach(estado.monitores, id: \.monitor) { monitor in
                        LabeledContent {
                            Text(monitor.completado ? "Listo" : "Sin completar")
                        } label: {
                            Text(monitor.monitor.nombre)
                        }
                    }
                } header: {
                    Text("Autodiagnósticos")
                } footer: {
                    Text("Son las pruebas que el coche hace solo mientras circulas. Tras borrar códigos o cambiar la batería tardan unos días en completarse.")
                }
            }

            if resultado.kilometrosDesdeBorrado != nil || resultado.kilometrosConTestigo != nil {
                Section("Historial") {
                    if let km = resultado.kilometrosConTestigo {
                        LabeledContent("Con el testigo encendido") { Text("\(km) km") }
                    }
                    if let km = resultado.kilometrosDesdeBorrado {
                        LabeledContent("Desde el último borrado de códigos") { Text("\(km) km") }
                    }
                }
            }

            Section("Vehículo") {
                if let vin = resultado.vin {
                    LabeledContent("Número de bastidor") {
                        Text(verbatim: vin.valor)
                            .font(.body.monospaced())
                            .textSelection(.enabled)
                            .privacySensitive()
                    }
                }
                LabeledContent("Protocolo") { Text(resultado.protocolo.nombre) }
                if let tension = resultado.tensionModulo {
                    LabeledContent("Tensión en la centralita") {
                        Text("\(tension, format: .number.precision(.fractionLength(1))) V")
                    }
                }
            }
        }
        .navigationTitle("Lectura del coche")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SeccionCodigos: View {
    @Environment(\.conocimiento) private var conocimiento
    let titulo: LocalizedStringKey
    let explicacion: LocalizedStringKey
    let vacio: LocalizedStringKey
    let grupos: [CodigosDeECU]

    private var conCodigos: [CodigosDeECU] { grupos.filter { !$0.codigos.isEmpty } }

    var body: some View {
        Section {
            if conCodigos.isEmpty {
                Text(vacio).foregroundStyle(.secondary)
            }
            ForEach(conCodigos, id: \.ecu) { grupo in
                ForEach(grupo.codigos, id: \.self) { codigo in
                    NavigationLink {
                        FichaView(codigo: codigo.texto)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: codigo.texto)
                                .font(.headline.monospaced())
                            if let explicacion = conocimiento?.explicacion(de: codigo) {
                                TituloExplicacion(explicacion: explicacion)
                                if let veredicto = explicacion.veredicto {
                                    EtiquetaGravedad(gravedad: veredicto.gravedad)
                                        .font(.subheadline)
                                }
                            }
                            Text("Centralita \(grupo.ecu)")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        } header: {
            Text(titulo)
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(explicacion)
                if !conCodigos.isEmpty {
                    Text("Toca un código para ver qué significa y qué hacer.")
                }
            }
        }
    }
}
