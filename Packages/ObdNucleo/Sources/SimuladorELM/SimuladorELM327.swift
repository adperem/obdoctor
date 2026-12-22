import ObdNucleo

/// Un ELM327 con un coche detrás. Recibe el texto que enviaría la app (con o sin retorno de carro) y
/// devuelve lo que escribiría el adaptador, hasta el prompt ">".
///
/// Imita el formato de la hoja de datos del ELM327: eco, SEARCHING..., cabeceras, espacios, tramas CAN
/// de ISO 15765-4 y mensajes clásicos con checksum. Simplificaciones conocidas:
/// - Un servicio que el coche no admite da NO DATA, no una respuesta negativa (7F).
/// - El checksum de J1850 se calcula como suma, igual que el de ISO 9141-2 y KWP2000.
/// Las capturas de coches reales dirán si hace falta afinarlo.
public struct SimuladorELM327: Sendable {
    public private(set) var coche: CocheSimulado
    /// Todo lo que ha recibido, normalizado (sin espacios ni retornos y en mayúsculas).
    public private(set) var comandosRecibidos: [String] = []

    private var eco = true
    private var saltosDeLinea = false
    private var espacios = true
    private var cabeceras = false
    private var protocoloEncontrado = false
    private var ultimoComando = ""

    public init(coche: CocheSimulado) {
        self.coche = coche
    }

    public mutating func procesar(_ entrada: String) -> String {
        let sinRetornos = String(entrada.filter { !$0.isNewline })
        var comando = sinRetornos.filter { $0 != " " }.uppercased()
        // Un retorno solo repite el último comando, como el ELM327.
        if comando.isEmpty {
            comando = ultimoComando
        } else {
            ultimoComando = comando
        }
        comandosRecibidos.append(comando)

        let conEco = eco
        let fin = saltosDeLinea ? "\r\n" : "\r"
        let lineas = comando.hasPrefix("AT") ? responderAT(String(comando.dropFirst(2))) : responderOBD(comando)
        var salida = conEco ? sinRetornos + fin : ""
        for linea in lineas {
            salida += linea + fin
        }
        return salida + fin + ">"
    }

    // MARK: - Comandos AT

    private mutating func responderAT(_ resto: String) -> [String] {
        switch resto {
        case "Z":
            eco = true
            saltosDeLinea = false
            espacios = true
            cabeceras = false
            protocoloEncontrado = false
            return ["", coche.version]
        case "I":
            return [coche.version]
        case "E0", "E1":
            eco = resto == "E1"
            return ["OK"]
        case "L0", "L1":
            saltosDeLinea = resto == "L1"
            return ["OK"]
        case "S0", "S1":
            espacios = resto == "S1"
            return ["OK"]
        case "H0", "H1":
            cabeceras = resto == "H1"
            return ["OK"]
        case "SP0":
            protocoloEncontrado = false
            return ["OK"]
        case "DPN":
            return [protocoloEncontrado ? "A" + String(coche.protocolo.rawValue) : "A0"]
        case "RV":
            let tension = (coche.tensionBateria * 10).rounded() / 10
            return ["\(tension)V"]
        default:
            return ["?"]
        }
    }

    // MARK: - Servicios OBD-II

    private mutating func responderOBD(_ comando: String) -> [String] {
        guard let bytes = Hex.bytes(comando), let servicio = bytes.first else { return ["?"] }
        var lineas: [String] = []
        if !protocoloEncontrado {
            lineas.append("SEARCHING...")
            guard coche.contactoPuesto else { return lineas + ["UNABLE TO CONNECT"] }
            protocoloEncontrado = true
        }
        let respuestas = mensajes(servicio: servicio, parametros: Array(bytes.dropFirst()))
        guard !respuestas.isEmpty else { return lineas + ["NO DATA"] }
        for (direccion, mensajesECU) in respuestas {
            for mensaje in mensajesECU {
                lineas.append(contentsOf: formatear(mensaje, direccion: direccion))
            }
        }
        return lineas
    }

    /// Mensajes lógicos de cada centralita que responde, antes de partirlos en tramas.
    private mutating func mensajes(servicio: UInt8, parametros: [UInt8]) -> [(String, [[UInt8]])] {
        var respuestas: [(String, [[UInt8]])] = []
        switch servicio {
        case 0x01:
            guard parametros.count == 1 else { return [] }
            let pid = parametros[0]
            for centralita in coche.centralitas {
                if pid % 0x20 == 0 {
                    let claves = Set(centralita.pids.keys)
                    guard pid == 0 || claves.contains(where: { $0 > pid }) else { continue }
                    respuestas.append((centralita.direccion, [[0x41, pid] + Self.mapaPIDs(base: pid, claves: claves)]))
                } else if let datos = centralita.pids[pid] {
                    respuestas.append((centralita.direccion, [[0x41, pid] + datos]))
                }
            }
        case 0x02:
            guard parametros.count == 2, parametros[1] == 0 else { return [] }
            for centralita in coche.centralitas {
                if let datos = centralita.congelados[parametros[0]] {
                    respuestas.append((centralita.direccion, [[0x42, parametros[0], 0x00] + datos]))
                }
            }
        case 0x03, 0x07, 0x0A:
            guard parametros.isEmpty, servicio != 0x0A || coche.admitePermanentes else { return [] }
            for centralita in coche.centralitas {
                let codigos = switch servicio {
                case 0x03: centralita.codigosAlmacenados
                case 0x07: centralita.codigosPendientes
                default: centralita.codigosPermanentes
                }
                respuestas.append((centralita.direccion, mensajesDeCodigos(codigos, respuesta: servicio + 0x40)))
            }
        case 0x04:
            guard parametros.isEmpty else { return [] }
            borrarCodigos()
            respuestas = coche.centralitas.map { ($0.direccion, [[UInt8(0x44)]]) }
        case 0x09:
            guard parametros.count == 1 else { return [] }
            for centralita in coche.centralitas {
                guard let vin = centralita.vin else { continue }
                switch parametros[0] {
                case 0x00:
                    respuestas.append((centralita.direccion, [[0x49, 0x00, 0x40, 0x00, 0x00, 0x00]]))
                case 0x02:
                    respuestas.append((centralita.direccion, mensajesDeVIN(vin)))
                default:
                    break
                }
            }
        default:
            return []
        }
        return respuestas
    }

    /// Mapa de bits de los 32 PID siguientes a `base`. El último bit dice si hay más PID después.
    static func mapaPIDs(base: UInt8, claves: Set<UInt8>) -> [UInt8] {
        var mapa: [UInt8] = [0, 0, 0, 0]
        for indice in 0..<32 {
            let pid = Int(base) + indice + 1
            let admitido = indice == 31
                ? claves.contains(where: { Int($0) > pid })
                : pid <= 0xFF && claves.contains(UInt8(pid))
            if admitido {
                mapa[indice / 8] |= 0x80 >> (indice % 8)
            }
        }
        return mapa
    }

    /// En CAN, un mensaje con el número de códigos. En los clásicos, mensajes de tres códigos rellenos con ceros.
    private func mensajesDeCodigos(_ codigos: [CodigoAveria], respuesta: UInt8) -> [[UInt8]] {
        let bytes = codigos.flatMap(\.bytes)
        if coche.protocolo.esCAN {
            return [[respuesta, UInt8(codigos.count)] + bytes]
        }
        var mensajes: [[UInt8]] = []
        var resto = bytes
        repeat {
            var trozo = Array(resto.prefix(6))
            trozo += Array(repeating: 0x00, count: 6 - trozo.count)
            mensajes.append([respuesta] + trozo)
            resto = Array(resto.dropFirst(6))
        } while !resto.isEmpty
        return mensajes
    }

    /// En CAN, un mensaje con el número de elementos y los 17 caracteres. En los clásicos, cinco mensajes
    /// numerados de 4 bytes, el primero relleno con ceros.
    private func mensajesDeVIN(_ vin: String) -> [[UInt8]] {
        let caracteres = Array(vin.utf8)
        if coche.protocolo.esCAN {
            return [[0x49, 0x02, 0x01] + caracteres]
        }
        let relleno = [UInt8](repeating: 0x00, count: max(0, 20 - caracteres.count)) + caracteres
        // Por pasos y con tipos: en una sola expresión, el compilador de Xcode 26 no llega a resolverla.
        return (0..<5).map { (indice: Int) -> [UInt8] in
            let inicio = indice * 4
            let cabecera: [UInt8] = [0x49, 0x02, UInt8(indice + 1)]
            return cabecera + relleno[inicio..<(inicio + 4)]
        }
    }

    /// Lo que hace el servicio 04 en un coche: borra los códigos almacenados y pendientes y la trama
    /// congelada, apaga el testigo, pone a cero las distancias y tiempos, y deja los monitores
    /// específicos sin completar. Los permanentes se quedan.
    private mutating func borrarCodigos() {
        for indice in coche.centralitas.indices {
            coche.centralitas[indice].codigosAlmacenados = []
            coche.centralitas[indice].codigosPendientes = []
            coche.centralitas[indice].congelados = [:]
            if var estado = coche.centralitas[indice].pids[0x01], estado.count >= 4 {
                estado[0] = 0
                estado[3] = estado[2]
                coche.centralitas[indice].pids[0x01] = estado
            }
            for pid: UInt8 in [0x21, 0x31, 0x4D, 0x4E] where coche.centralitas[indice].pids[pid] != nil {
                coche.centralitas[indice].pids[pid] = [0x00, 0x00]
            }
        }
    }

    // MARK: - Formato de salida

    private func formatear(_ mensaje: [UInt8], direccion: String) -> [String] {
        let separador = espacios ? " " : ""
        func hex(_ bytes: [UInt8]) -> String {
            bytes.map(Hex.texto).joined(separator: separador)
        }
        guard coche.protocolo.esCAN else {
            let cabecera = Hex.bytes(direccion) ?? []
            let suma = (cabecera + mensaje).reduce(UInt8(0)) { $0 &+ $1 }
            return [cabeceras ? hex(cabecera + mensaje + [suma]) : hex(mensaje)]
        }
        var tramas: [[UInt8]] = []
        if mensaje.count <= 7 {
            tramas = [[UInt8(mensaje.count)] + mensaje]
        } else {
            tramas.append([0x10 | UInt8(mensaje.count >> 8), UInt8(mensaje.count & 0xFF)] + Array(mensaje.prefix(6)))
            var resto = Array(mensaje.dropFirst(6))
            var secuencia: UInt8 = 1
            while !resto.isEmpty {
                tramas.append([0x20 | secuencia] + Array(resto.prefix(7)))
                resto = Array(resto.dropFirst(7))
                secuencia = (secuencia + 1) & 0x0F
            }
        }
        if coche.rellenoCAN {
            tramas = tramas.map { $0 + [UInt8](repeating: 0x55, count: 8 - $0.count) }
        }
        if cabeceras {
            let cabecera = direccion.count == 3 ? direccion : hex(Hex.bytes(direccion) ?? [])
            return tramas.map { cabecera + separador + hex($0) }
        }
        // Sin cabeceras, el ELM327 quita el PCI. En varias tramas, primero la longitud y luego "n:" por trama.
        if mensaje.count <= 7 {
            return [hex(mensaje)]
        }
        let longitud = String(mensaje.count, radix: 16, uppercase: true)
        var lineas = [String(repeating: "0", count: max(0, 3 - longitud.count)) + longitud]
        for (indice, trama) in tramas.enumerated() {
            let datos = Array(trama.dropFirst(indice == 0 ? 2 : 1))
            lineas.append(Hex.digito(UInt8(indice & 0x0F)) + ":" + separador + hex(datos))
        }
        return lineas
    }
}
