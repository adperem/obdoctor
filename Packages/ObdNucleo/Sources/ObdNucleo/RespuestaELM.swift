import Foundation

/// Errores que el propio adaptador escribe en lugar de datos.
public enum ErrorELM: Error, Equatable, Sendable {
    /// NO DATA: la centralita no respondió a ese PID o servicio.
    case sinDatos
    /// UNABLE TO CONNECT: no encontró ningún protocolo. Suele ser el contacto quitado.
    case noConecta
    /// ?: el adaptador no entiende el comando. Típico de clones que no implementan todo.
    case comandoDesconocido
    /// STOPPED o una alerta de tensión: la lectura se cortó.
    case detenido
    /// BUS INIT ERROR, CAN ERROR, DATA ERROR y similares.
    case errorBus
    /// BUFFER FULL: el adaptador no da abasto. Típico de clones lentos.
    case bufferLleno
    /// Una línea que no es ni un error conocido ni hexadecimal. No se guarda su contenido: podría llevar el VIN.
    case respuestaInvalida
    case respuestaDemasiadoLarga
    case sinRespuesta
}

/// Limpieza del texto que devuelve el ELM327: eco, avisos de búsqueda, prompt y errores.
/// Todo lo que llega del adaptador es entrada no confiable.
public enum RespuestaELM {
    /// Una respuesta OBD-II real no llega a 1 KB; un VIN en CAN ocupa unas 100 letras.
    public static let longitudMaxima = 8192

    /// Líneas de datos de un comando OBD-II, en hexadecimal sin espacios y en mayúsculas.
    public static func lineasDeDatos(_ bruto: String, comandoEnviado: String) throws(ErrorELM) -> [String] {
        let lineas = try lineasLimpias(bruto, comandoEnviado: comandoEnviado)
        var datos: [String] = []
        for linea in lineas {
            if let fallo = error(en: linea) { throw fallo }
            let compacta = linea.filter { $0 != " " }.uppercased()
            guard !compacta.isEmpty, compacta.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
                throw ErrorELM.respuestaInvalida
            }
            datos.append(compacta)
        }
        guard !datos.isEmpty else { throw ErrorELM.sinRespuesta }
        return datos
    }

    /// Respuesta de un comando AT: la última línea con contenido ("ELM327 v1.5", "12.6V", "A6", "OK").
    public static func textoAT(_ bruto: String, comandoEnviado: String) throws(ErrorELM) -> String {
        let lineas = try lineasLimpias(bruto, comandoEnviado: comandoEnviado)
        for linea in lineas {
            if let fallo = error(en: linea) { throw fallo }
        }
        guard let ultima = lineas.last else { throw ErrorELM.sinRespuesta }
        return ultima
    }

    /// Tensión de la respuesta de ATRV ("12.6V"). Nil si no es un número razonable.
    public static func tension(_ texto: String) -> Double? {
        var limpio = texto.trimmingCharacters(in: .whitespaces).uppercased()
        if limpio.hasSuffix("V") { limpio.removeLast() }
        guard let valor = Double(limpio), valor >= 0, valor < 40 else { return nil }
        return valor
    }

    static func lineasLimpias(_ bruto: String, comandoEnviado: String) throws(ErrorELM) -> [String] {
        guard bruto.utf8.count <= longitudMaxima else { throw ErrorELM.respuestaDemasiadoLarga }
        let eco = normalizar(comandoEnviado)
        var resultado: [String] = []
        // El ELM327 puede colar bytes 00 espurios: se ignoran, como pide su hoja de datos.
        // isNewline cubre "\r", "\n" y "\r\n", que en Swift es un solo carácter.
        let sinNulos = bruto.filter { $0 != "\0" }
        for trozo in sinNulos.split(whereSeparator: { $0.isNewline || $0 == ">" }) {
            var linea = trozo.trimmingCharacters(in: .whitespaces)
            let mayusculas = linea.uppercased()
            if mayusculas.hasPrefix("SEARCHING") { continue }
            if mayusculas.hasPrefix("BUS INIT") {
                if mayusculas.contains("ERROR") { throw ErrorELM.errorBus }
                // "BUS INIT: ...OK" puede ir seguido de datos en la misma línea.
                guard let rango = linea.range(of: "OK", options: .caseInsensitive) else { continue }
                linea = String(linea[rango.upperBound...]).trimmingCharacters(in: .whitespaces)
            }
            if linea.isEmpty { continue }
            if resultado.isEmpty, normalizar(linea) == eco { continue }
            resultado.append(linea)
        }
        return resultado
    }

    /// Los mensajes se buscan dentro de la línea: BUFFER FULL y los errores pueden ir pegados a datos
    /// incompletos. Una línea de datos solo tiene dígitos hexadecimales, así que no hay falsos positivos.
    static func error(en linea: String) -> ErrorELM? {
        let texto = linea.uppercased()
        if texto == "?" { return .comandoDesconocido }
        if texto.contains("NO DATA") { return .sinDatos }
        if texto.contains("UNABLE TO CONNECT") { return .noConecta }
        if texto.contains("BUFFER FULL") { return .bufferLleno }
        if ["STOPPED", "LV RESET", "ACT ALERT", "LP ALERT"].contains(where: { texto.contains($0) }) { return .detenido }
        // CAN ERROR, BUS ERROR, DATA ERROR, <RX ERROR, ERR94 y BUS BUSY.
        if texto.contains("ERR") || texto.contains("BUS BUSY") { return .errorBus }
        return nil
    }

    private static func normalizar(_ texto: String) -> String {
        texto.uppercased().filter { $0 != " " }
    }
}
