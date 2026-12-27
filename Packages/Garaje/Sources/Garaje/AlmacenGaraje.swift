import Foundation

public enum ErrorAlmacen: Error, Equatable, Sendable {
    /// El archivo no se entiende. Se ha apartado, sin borrarlo, y el garaje empieza vacío.
    case danado
    case lectura
    case escritura
}

/// El garaje en un archivo JSON, cifrado por iOS mientras el iPhone está bloqueado (ADR-0030).
public struct AlmacenGaraje: Sendable {
    public let archivo: URL

    public init(archivo: URL) {
        self.archivo = archivo
    }

    /// Sin archivo todavía, un garaje vacío.
    public func cargar() throws(ErrorAlmacen) -> Garaje {
        guard FileManager.default.fileExists(atPath: archivo.path) else { return Garaje() }
        let datos: Data
        do {
            datos = try Data(contentsOf: archivo)
        } catch {
            // Por ejemplo, con el iPhone bloqueado. No se toca el archivo.
            throw ErrorAlmacen.lectura
        }
        do {
            let garaje = try JSONDecoder().decode(Garaje.self, from: datos)
            guard garaje.version == Garaje.versionActual else { throw ErrorAlmacen.danado }
            return garaje
        } catch {
            apartar()
            throw ErrorAlmacen.danado
        }
    }

    public func guardar(_ garaje: Garaje) throws(ErrorAlmacen) {
        do {
            try FileManager.default.createDirectory(
                at: archivo.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            var opciones: Data.WritingOptions = [.atomic]
            #if os(iOS)
            opciones.insert(.completeFileProtection)
            #endif
            try JSONEncoder().encode(garaje).write(to: archivo, options: opciones)
        } catch {
            throw ErrorAlmacen.escritura
        }
    }

    /// Borra los archivos apartados por ilegibles: también tienen datos del usuario.
    public func borrarApartados() {
        let carpeta = archivo.deletingLastPathComponent()
        let archivos = (try? FileManager.default.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: nil)) ?? []
        for apartado in archivos where apartado.lastPathComponent.hasPrefix("garaje-danado-") {
            try? FileManager.default.removeItem(at: apartado)
        }
    }

    /// Renombra el archivo ilegible para no pisarlo con el siguiente guardado.
    private func apartar() {
        let nombre = "garaje-danado-\(Int(Date().timeIntervalSince1970)).json"
        let destino = archivo.deletingLastPathComponent().appendingPathComponent(nombre)
        try? FileManager.default.moveItem(at: archivo, to: destino)
    }
}
