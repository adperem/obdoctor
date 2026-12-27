import Foundation
import UIKit

/// Un trozo de un documento, en el orden en que se lee.
struct BloquePDF: Equatable {
    enum Estilo: Equatable {
        case titulo
        case apartado
        case destacado
        case texto
        case nota
    }

    let estilo: Estilo
    let texto: String

    init(_ estilo: Estilo, _ texto: String) {
        self.estilo = estilo
        self.texto = texto
    }
}

/// Dibuja los bloques en A4, pasando de página cuando no caben.
@MainActor
enum GeneradorPDF {
    private static let pagina = CGRect(x: 0, y: 0, width: 595, height: 842)
    private static let margen: CGFloat = 50

    static func datos(_ bloques: [BloquePDF], marcaDeAgua: String? = nil) -> Data {
        let renderizador = UIGraphicsPDFRenderer(bounds: pagina)
        return renderizador.pdfData { contexto in
            let ancho = pagina.width - 2 * margen
            var y = margen

            func nuevaPagina() {
                contexto.beginPage()
                y = margen
                if let marcaDeAgua {
                    let atributos: [NSAttributedString.Key: Any] = [
                        .font: UIFont.boldSystemFont(ofSize: 13),
                        .foregroundColor: UIColor.systemRed,
                    ]
                    (marcaDeAgua as NSString).draw(at: CGPoint(x: margen, y: margen - 28), withAttributes: atributos)
                }
            }

            nuevaPagina()
            for bloque in bloques {
                let texto = NSAttributedString(string: bloque.texto, attributes: atributos(bloque.estilo))
                let alto = ceil(texto.boundingRect(
                    with: CGSize(width: ancho, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    context: nil
                ).height)
                if bloque.estilo == .apartado { y += 8 }
                if y + alto > pagina.height - margen { nuevaPagina() }
                texto.draw(
                    with: CGRect(x: margen, y: y, width: ancho, height: alto),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    context: nil
                )
                y += alto + 6
            }
        }
    }

    private static func atributos(_ estilo: BloquePDF.Estilo) -> [NSAttributedString.Key: Any] {
        let fuente: UIFont = switch estilo {
        case .titulo: .boldSystemFont(ofSize: 20)
        case .apartado: .boldSystemFont(ofSize: 14)
        case .destacado: .boldSystemFont(ofSize: 11)
        case .texto: .systemFont(ofSize: 11)
        case .nota: .systemFont(ofSize: 9)
        }
        let color: UIColor = estilo == .nota ? .darkGray : .black
        return [.font: fuente, .foregroundColor: color]
    }
}
