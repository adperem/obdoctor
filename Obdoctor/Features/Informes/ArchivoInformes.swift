import Foundation

/// Los PDF generados, dentro de la app y cifrados mientras el iPhone está bloqueado. Solo salen de aquí
/// cuando el usuario los comparte.
struct ArchivoInformes {
    enum Tipo: String {
        case compraventa = "Compraventa"
        case itv = "Pre-ITV"
    }

    let carpeta: URL

    init(carpeta: URL = GarajeModelo.carpetaPorDefecto.appending(path: "Informes", directoryHint: .isDirectory)) {
        self.carpeta = carpeta
    }

    func guardar(_ datos: Data, tipo: Tipo, fecha: Date = Date()) throws -> URL {
        try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        let sello = fecha.formatted(.iso8601.year().month().day().dateSeparator(.dash)
            .time(includingFractionalSeconds: false).timeSeparator(.omitted))
        let archivo = carpeta.appending(path: "\(tipo.rawValue)-\(sello).pdf")
        try datos.write(to: archivo, options: [.atomic, .completeFileProtection])
        return archivo
    }

    /// Los guardados de un tipo, el más reciente primero.
    func lista(_ tipo: Tipo) -> [URL] {
        let todos = (try? FileManager.default.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: nil)) ?? []
        return todos
            .filter { $0.pathExtension == "pdf" && $0.lastPathComponent.hasPrefix(tipo.rawValue) }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    func borrar(_ archivo: URL) {
        try? FileManager.default.removeItem(at: archivo)
    }

    func borrarTodo() {
        try? FileManager.default.removeItem(at: carpeta)
    }
}
