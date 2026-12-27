import Conocimiento
import Foundation
import Informes
import ObdNucleo
import SwiftUI

/// Los textos de una señal del informe, como cadenas: la pantalla y el PDF dicen lo mismo.
struct TextoSenal: Equatable {
    let titulo: String
    let detalles: [String]
}

extension Senal.Nivel {
    var etiqueta: String {
        switch self {
        case .alerta: String(localized: "Alerta")
        case .atencion: String(localized: "A mirar")
        case .sinDato: String(localized: "Sin dato")
        case .correcto: String(localized: "Correcto")
        }
    }

    var icono: String {
        switch self {
        case .alerta: "xmark.octagon.fill"
        case .atencion: "exclamationmark.triangle.fill"
        case .sinDato: "questionmark.circle"
        case .correcto: "checkmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .alerta: .red
        case .atencion: .orange
        case .sinDato: .secondary
        case .correcto: .green
        }
    }
}

struct RedactorInforme {
    let conocimiento: BaseConocimiento
    /// Para un anuncio: del bastidor solo se ven el principio y el final.
    let ocultarBastidor: Bool

    private func bastidor(_ texto: String) -> String {
        guard ocultarBastidor else { return texto }
        guard texto.count > 6 else { return "******" }
        return String(texto.prefix(3)) + String(repeating: "*", count: texto.count - 6) + String(texto.suffix(3))
    }

    private func titulo(de codigo: CodigoAveria) -> String {
        let explicacion = conocimiento.explicacion(de: codigo)
        if let ficha = explicacion.ficha { return ficha.titulo }
        if let automatico = explicacion.tituloAutomatico {
            return String(localized: "\(automatico) (traducción automática, sin revisar)")
        }
        return explicacion.obdex?.tituloIngles ?? String(localized: "Código del fabricante")
    }

    func texto(_ senal: Senal) -> TextoSenal {
        switch senal.asunto {
        case .vinCoincide(let vin):
            return TextoSenal(titulo: String(localized: "El bastidor coincide con la documentación"), detalles: [bastidor(vin)])
        case .vinDistinto(let centralita, let documentos):
            return TextoSenal(
                titulo: String(localized: "El bastidor NO coincide con la documentación"),
                detalles: [
                    String(localized: "Centralita: \(bastidor(centralita))"),
                    String(localized: "Documentación: \(bastidor(documentos))"),
                    String(localized: "No sigas sin aclararlo. Puede ser una centralita cambiada o algo peor."),
                ]
            )
        case .vinSinComparar(let centralita):
            guard let centralita else {
                return TextoSenal(titulo: String(localized: "El coche no da su bastidor"), detalles: [])
            }
            return TextoSenal(
                titulo: String(localized: "Bastidor sin comparar"),
                detalles: [String(localized: "Centralita: \(bastidor(centralita))")]
            )
        case .testigo(let encendido):
            guard let encendido else {
                return TextoSenal(titulo: String(localized: "El coche no dice cómo está el testigo"), detalles: [])
            }
            if encendido {
                return TextoSenal(titulo: String(localized: "Testigo del motor encendido"), detalles: [])
            }
            return TextoSenal(
                titulo: String(localized: "Testigo del motor apagado"),
                detalles: [String(localized: "Comprueba que se enciende al dar el contacto y se apaga al arrancar.")]
            )
        case .sinCodigos:
            return TextoSenal(titulo: String(localized: "Sin códigos de avería"), detalles: [])
        case .codigos(let guardados, let pendientes, let permanentes):
            var detalles: [String] = []
            detalles += guardados.map { String(localized: "\($0.texto), guardado: \(titulo(de: $0))") }
            detalles += pendientes.map { String(localized: "\($0.texto), pendiente: \(titulo(de: $0))") }
            detalles += permanentes.map { String(localized: "\($0.texto), permanente: \(titulo(de: $0))") }
            return TextoSenal(titulo: String(localized: "Códigos de avería"), detalles: detalles)
        case .borrado(let kilometros, let minutos):
            var detalles: [String] = []
            if let kilometros { detalles.append(String(localized: "Hace \(kilometros) km.")) }
            if let minutos { detalles.append(String(localized: "Hace \(minutos / 60) horas de motor encendido.")) }
            let titulo: String
            switch senal.nivel {
            case .alerta:
                titulo = String(localized: "Códigos borrados hace muy poco")
                detalles.append(String(localized: "Las averías pueden no haber vuelto a salir todavía. Conduce el coche y léelo otra vez."))
            case .atencion:
                titulo = String(localized: "Códigos borrados hace poco")
            case .sinDato:
                titulo = String(localized: "El coche no dice cuándo se borraron códigos")
            case .correcto:
                titulo = String(localized: "Sin borrado reciente de códigos")
            }
            return TextoSenal(titulo: titulo, detalles: detalles)
        case .monitores(let sinCompletar, let total):
            guard !sinCompletar.isEmpty else {
                return TextoSenal(titulo: String(localized: "Autodiagnósticos completos (\(total))"), detalles: [])
            }
            return TextoSenal(
                titulo: String(localized: "Autodiagnósticos sin completar: \(sinCompletar.count) de \(total)"),
                detalles: [
                    sinCompletar.map(\.nombreEnTexto).formatted(.list(type: .and)),
                    String(localized: "Pasa al borrar códigos o al cambiar la batería."),
                ]
            )
        case .recorridoConTestigo(let kilometros):
            return TextoSenal(titulo: String(localized: "Ha circulado \(kilometros) km con el testigo encendido"), detalles: [])
        case .kilometros(let centralita, let cuadro):
            var detalles: [String] = []
            if let centralita { detalles.append(String(localized: "Centralita: \(centralita) km")) }
            if let cuadro { detalles.append(String(localized: "Cuadro: \(cuadro) km")) }
            let titulo: String
            switch senal.nivel {
            case .alerta:
                titulo = String(localized: "El cuadro marca menos kilómetros que la centralita")
                detalles.append(String(localized: "Posible cuentakilómetros manipulado."))
            case .atencion:
                titulo = String(localized: "Los kilómetros no cuadran")
            case .sinDato:
                titulo = centralita == nil
                    ? String(localized: "El coche no publica sus kilómetros")
                    : String(localized: "Kilómetros sin comparar")
            case .correcto:
                titulo = String(localized: "Los kilómetros cuadran")
            }
            return TextoSenal(titulo: titulo, detalles: detalles)
        case .bateria(let voltios):
            guard let voltios else {
                return TextoSenal(titulo: String(localized: "Sin dato de la batería"), detalles: [])
            }
            let valor = voltios.formatted(.number.precision(.fractionLength(1)))
            let titulo = senal.nivel == .correcto
                ? String(localized: "Batería: \(valor) V")
                : String(localized: "Batería baja: \(valor) V")
            return TextoSenal(titulo: titulo, detalles: [])
        case .revisionVisual(let fallos, let sinContestar):
            var detalles = fallos.map(\.defecto)
            if sinContestar > 0 { detalles.append(String(localized: "Preguntas sin contestar: \(sinContestar).")) }
            let titulo = fallos.isEmpty
                ? String(localized: "Revisión visual sin fallos anotados")
                : String(localized: "Revisión visual: \(fallos.count) fallos")
            return TextoSenal(titulo: titulo, detalles: detalles)
        }
    }

    /// El documento entero.
    func bloques(_ informe: InformeCompraventa, fecha: Date) -> [BloquePDF] {
        var bloques = [
            BloquePDF(.titulo, String(localized: "Informe de un coche usado")),
            BloquePDF(.texto, fecha.formatted(date: .long, time: .shortened)),
            BloquePDF(.texto, String(localized: "Alertas: \(informe.numeroAlertas). A mirar: \(informe.numeroAvisos). Sin dato: \(informe.numeroSinDato).")),
        ]
        for senal in informe.senales {
            let texto = texto(senal)
            bloques.append(BloquePDF(.destacado, "\(senal.nivel.etiqueta): \(texto.titulo)"))
            bloques += texto.detalles.map { BloquePDF(.texto, $0) }
        }
        bloques.append(BloquePDF(.apartado, String(localized: "Antes de pagar")))
        bloques.append(BloquePDF(.texto, String(localized: "Pide el informe del vehículo a la DGT: titulares, cargas e ITV.")))
        bloques.append(BloquePDF(.nota, String(localized: "Refleja lo que el coche contestó en ese momento. No sustituye la revisión de un taller ni garantiza el estado del vehículo.")))
        return bloques
    }
}
