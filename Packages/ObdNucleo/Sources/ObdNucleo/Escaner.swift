import Foundation

public struct InformacionAdaptador: Equatable, Sendable {
    /// Lo que declara el adaptador ("ELM327 v1.5"). Los clones mienten a menudo.
    public let version: String
    public let protocolo: Protocolo
    /// Tensión en el conector (ATRV). Nil si el adaptador no la da.
    public let tensionBateria: Double?
}

/// Lo que se sabe del coche tras un escaneo. Cada lectura es opcional: muchos coches no admiten todos los PID.
public struct ResultadoEscaneo: Equatable, Sendable {
    public let protocolo: Protocolo
    /// PID del servicio 01 que admite alguna centralita.
    public let pidsAdmitidos: Set<UInt8>
    /// Estado de la centralita principal (la de dirección más baja; en CAN, el motor).
    public let estado: EstadoDiagnostico?
    public let almacenados: [CodigosDeECU]
    public let pendientes: [CodigosDeECU]
    /// Nil si el coche no admite el servicio 0A (los anteriores a 2010, más o menos).
    public let permanentes: [CodigosDeECU]?
    /// Nil si ninguna centralita guardó datos al fallar, o si el adaptador no los da.
    public let congelados: DatosCongelados?
    public let vin: VIN?
    public let kilometrosDesdeBorrado: Int?
    public let minutosDesdeBorrado: Int?
    public let kilometrosConTestigo: Int?
    public let minutosConTestigo: Int?
    public let tensionModulo: Double?
    public let odometro: Double?

    /// Códigos que quita el servicio 04: los almacenados y los pendientes de todas las centralitas, sin
    /// repetir. Los permanentes no se borran con un lector.
    public var codigosBorrables: [CodigoAveria] {
        Set((almacenados + pendientes).flatMap(\.codigos)).sorted()
    }

    /// Todos los códigos que da el coche, también los permanentes, sin repetir.
    public var codigosPresentes: [CodigoAveria] {
        Set((almacenados + pendientes + (permanentes ?? [])).flatMap(\.codigos)).sorted()
    }
}

public enum ErrorEscaner: Error, Equatable, Sendable {
    /// No contesta a tiempo. Puede estar apagado, lejos o ser un clon muy lento.
    case adaptadorNoResponde
    /// No entiende un comando imprescindible (ATE0, ATH1 o ATSP0). Típico de clones malos.
    case adaptadorNoCompatible
    /// El adaptador no encuentra el coche: casi siempre, el contacto quitado.
    case sinContacto
    /// El coche usa un protocolo que no es de turismos (J1939) o el adaptador no lo dice.
    case protocoloNoAdmitido
    case desconectado
    case cancelado
    /// Se pidió escanear o borrar antes de conectar.
    case sinConectar
    /// Errores repetidos del bus o respuestas que no se pueden interpretar, después de los reintentos.
    case comunicacion
    /// La lista blanca rechazó el comando; en el borrado, por confirmación caducada o sin códigos.
    case listaBlanca(ErrorListaBlanca)
    /// El coche no confirmó el borrado.
    case borradoSinRespuesta
    /// El coche da revoluciones: no se borra con el motor en marcha (ADR-0020).
    case motorEnMarcha
    /// El coche se mueve: un híbrido en eléctrico circula con 0 rpm.
    case cocheEnMovimiento
    /// El coche no da las revoluciones o la velocidad, y el usuario no ha confirmado que está parado.
    case paradaSinComprobar
}

/// Tiempos de espera y reintentos. Los valores por defecto dejan margen a los clones lentos y a la
/// búsqueda de protocolo en coches con ISO 9141-2 o KWP2000, que tarda varios segundos.
public struct TiemposEscaner: Sendable {
    public var reinicio: Duration = .seconds(5)
    public var comandoAT: Duration = .seconds(2)
    public var busquedaProtocolo: Duration = .seconds(20)
    public var peticion: Duration = .seconds(5)
    /// Reintentos ante errores pasajeros del bus (CAN ERROR, BUFFER FULL, líneas corruptas).
    public var reintentos: Int = 2

    public init() {}
}

/// Secuencia de diagnóstico sobre cualquier canal: arranque del adaptador, detección del protocolo,
/// lectura del estado, los códigos y el VIN, y borrado con confirmación.
/// Solo lectura salvo el borrado, que exige una `ConfirmacionBorrado` vigente (ADR-0020).
public actor Escaner {
    private let canal: any CanalELM
    private let tiempos: TiemposEscaner
    private let reloj: @Sendable () -> Date
    public private(set) var informacion: InformacionAdaptador?
    /// PID que admite el coche conectado. Se leen una vez por conexión: no cambian.
    private var pidsDelCoche: Set<UInt8>?

    public init(canal: any CanalELM, tiempos: TiemposEscaner = TiemposEscaner(), reloj: @escaping @Sendable () -> Date = { Date() }) {
        self.canal = canal
        self.tiempos = tiempos
        self.reloj = reloj
    }

    // MARK: - Operaciones

    /// Reinicia y configura el adaptador y busca el protocolo del coche (con el contacto puesto).
    public func conectar() async throws(ErrorEscaner) -> InformacionAdaptador {
        informacion = nil
        pidsDelCoche = nil
        let version = try await atObligatorio(.reiniciar, tiempo: tiempos.reinicio)
        _ = try await atObligatorio(.ecoDesactivado)
        // Opcionales: el análisis de respuestas admite saltos de línea y espacios.
        _ = try await at(.saltosDeLineaDesactivados)
        _ = try await at(.espaciosDesactivados)
        _ = try await atObligatorio(.cabecerasActivadas)
        _ = try await atObligatorio(.protocoloAutomatico)

        // La primera petición obliga al adaptador a buscar el protocolo.
        switch try await lineas(.datosActuales(pid: 0x00), tiempo: tiempos.busquedaProtocolo, reintentos: tiempos.reintentos) {
        case .success:
            break
        case .failure(.noConecta), .failure(.sinDatos):
            throw ErrorEscaner.sinContacto
        case .failure:
            throw ErrorEscaner.comunicacion
        }

        guard case .success(let dpn) = try await at(.describirProtocoloNumero),
              let protocolo = Protocolo(respuestaDPN: dpn)
        else { throw ErrorEscaner.protocoloNoAdmitido }

        var tension: Double?
        if case .success(let texto) = try await at(.tensionBateria) {
            tension = RespuestaELM.tension(texto)
        }
        let resultado = InformacionAdaptador(version: version, protocolo: protocolo, tensionBateria: tension)
        informacion = resultado
        return resultado
    }

    /// Lee todo lo que la app necesita para los tres momentos: testigo, ITV y compraventa.
    public func escanear() async throws(ErrorEscaner) -> ResultadoEscaneo {
        guard let protocolo = informacion?.protocolo else { throw ErrorEscaner.sinConectar }
        let admitidos = try await pidsAdmitidos(protocolo)
        pidsDelCoche = admitidos

        let estado = try await leerPID(0x01, admitidos, protocolo, DecodificadorPID.estadoDiagnostico)
        let almacenados = try await codigos(.codigosAlmacenados, servicio: 0x03, protocolo) ?? []
        let pendientes = try await codigos(.codigosPendientes, servicio: 0x07, protocolo) ?? []
        let permanentes = try await codigos(.codigosPermanentes, servicio: 0x0A, protocolo)

        let congelados = try await datosCongelados(protocolo)

        var vin: VIN?
        if let mensajes = try await pedir(.informacionVehiculo(pid: 0x02), protocolo) {
            vin = try? LectorVIN.vin(mensajes, protocolo: protocolo)
        }

        let kilometrosDesdeBorrado = try await leerPID(0x31, admitidos, protocolo, DecodificadorPID.kilometros)
        let minutosDesdeBorrado = try await leerPID(0x4E, admitidos, protocolo, DecodificadorPID.minutos)
        let kilometrosConTestigo = try await leerPID(0x21, admitidos, protocolo, DecodificadorPID.kilometros)
        let minutosConTestigo = try await leerPID(0x4D, admitidos, protocolo, DecodificadorPID.minutos)
        let tensionModulo = try await leerPID(0x42, admitidos, protocolo, DecodificadorPID.tensionModulo)
        let odometro = try await leerPID(0xA6, admitidos, protocolo, DecodificadorPID.odometro)

        return ResultadoEscaneo(
            protocolo: protocolo,
            pidsAdmitidos: admitidos,
            estado: estado,
            almacenados: almacenados,
            pendientes: pendientes,
            permanentes: permanentes,
            congelados: congelados,
            vin: vin,
            kilometrosDesdeBorrado: kilometrosDesdeBorrado,
            minutosDesdeBorrado: minutosDesdeBorrado,
            kilometrosConTestigo: kilometrosConTestigo,
            minutosConTestigo: minutosConTestigo,
            tensionModulo: tensionModulo,
            odometro: odometro
        )
    }

    /// Una lectura de los datos en vivo. La velocidad va primero, y la más alta que dé una centralita: si el
    /// coche se mueve no se lee nada más.
    public func leerEnVivo() async throws(ErrorEscaner) -> LecturaEnVivo {
        guard let protocolo = informacion?.protocolo else { throw ErrorEscaner.sinConectar }
        let admitidos: Set<UInt8>
        if let pidsDelCoche {
            admitidos = pidsDelCoche
        } else {
            admitidos = try await pidsAdmitidos(protocolo)
            pidsDelCoche = admitidos
        }

        var velocidad: Int?
        if admitidos.contains(0x0D) {
            velocidad = try await maximo(pid: 0x0D, protocolo, DecodificadorPID.velocidad)
        }
        if let velocidad, velocidad > 0 {
            return LecturaEnVivo(motor: LecturaMotor(velocidad: velocidad))
        }
        let revoluciones = try await leerPID(0x0C, admitidos, protocolo, DecodificadorPID.revoluciones)
        let temperatura = try await leerPID(0x05, admitidos, protocolo, DecodificadorPID.temperaturaRefrigerante)
        let carga = try await leerPID(0x04, admitidos, protocolo, DecodificadorPID.cargaMotor)
        var tension = try await leerPID(0x42, admitidos, protocolo, DecodificadorPID.tensionModulo)
        if tension == nil, case .success(let texto) = try await at(.tensionBateria) {
            tension = RespuestaELM.tension(texto)
        }
        return LecturaEnVivo(
            motor: LecturaMotor(carga: carga, temperatura: temperatura, revoluciones: revoluciones, velocidad: velocidad),
            tension: tension
        )
    }

    /// Tensión en el conector (ATRV). La contesta el adaptador, sin preguntar al coche: sirve para muestrear
    /// rápido mientras se arranca. Nil si no la da o no se entiende.
    public func leerTension() async throws(ErrorEscaner) -> Double? {
        guard informacion != nil else { throw ErrorEscaner.sinConectar }
        guard case .success(let texto) = try await at(.tensionBateria) else { return nil }
        return RespuestaELM.tension(texto)
    }

    /// Las revoluciones más altas que dé una centralita. Nil si ninguna las da.
    public func leerRevoluciones() async throws(ErrorEscaner) -> Double? {
        guard let protocolo = informacion?.protocolo else { throw ErrorEscaner.sinConectar }
        return try await maximo(pid: 0x0C, protocolo, DecodificadorPID.revoluciones)
    }

    /// Borra los códigos (servicio 04) con el coche quieto y el motor parado. Sin reintentos: no se repite a ciegas.
    public func borrarCodigos(_ confirmacion: ConfirmacionBorrado) async throws(ErrorEscaner) {
        guard let protocolo = informacion?.protocolo else { throw ErrorEscaner.sinConectar }
        // Una confirmación que no vale se rechaza sin hablar con el coche. Al enviar se comprueba otra vez.
        do {
            _ = try ListaBlanca.autorizar(.borrarCodigos(confirmacion), ahora: reloj())
        } catch {
            throw ErrorEscaner.listaBlanca(error)
        }
        // Justo antes de borrar, y no con el dato del último escaneo: el motor puede haber arrancado después.
        let revoluciones = try await maximo(pid: 0x0C, protocolo, DecodificadorPID.revoluciones)
        if let revoluciones, revoluciones > 0 { throw ErrorEscaner.motorEnMarcha }
        let velocidad = try await maximo(pid: 0x0D, protocolo, DecodificadorPID.velocidad)
        if let velocidad, velocidad > 0 { throw ErrorEscaner.cocheEnMovimiento }
        if revoluciones == nil || velocidad == nil, !confirmacion.paradoConfirmado {
            throw ErrorEscaner.paradaSinComprobar
        }
        switch try await lineas(.borrarCodigos(confirmacion), tiempo: tiempos.peticion, reintentos: 0) {
        case .success(let lineasDatos):
            guard let mensajes = try? Ensamblador.mensajes(lineasDatos, protocolo: protocolo),
                  mensajes.contains(where: { $0.datos.first == 0x44 })
            else { throw ErrorEscaner.borradoSinRespuesta }
        case .failure:
            throw ErrorEscaner.borradoSinRespuesta
        }
    }

    // MARK: - Lecturas

    /// PID admitidos por bloques de 32 (00, 20, 40...) mientras el bloque anterior indique que hay más.
    private func pidsAdmitidos(_ protocolo: Protocolo) async throws(ErrorEscaner) -> Set<UInt8> {
        var admitidos = Set<UInt8>()
        var base: UInt8 = 0x00
        while true {
            guard let mensajes = try await pedir(.datosActuales(pid: base), protocolo) else { break }
            var bloque = Set<UInt8>()
            for mensaje in mensajes {
                if let datos = try? DecodificadorPID.datos(mensaje, pid: base),
                   let pids = try? DecodificadorPID.pidsAdmitidos(base: base, datos) {
                    bloque.formUnion(pids)
                }
            }
            admitidos.formUnion(bloque)
            let siguiente = Int(base) + 0x20
            guard siguiente <= 0xE0, bloque.contains(UInt8(siguiente)) else { break }
            base = UInt8(siguiente)
        }
        return admitidos
    }

    /// Un PID admitido, de la centralita principal que lo da. Nil si no se admite, no responde o no se entiende.
    private func leerPID<Valor>(
        _ pid: UInt8,
        _ admitidos: Set<UInt8>,
        _ protocolo: Protocolo,
        _ decodificar: ([UInt8]) throws(ErrorRespuesta) -> Valor
    ) async throws(ErrorEscaner) -> Valor? {
        guard admitidos.contains(pid), let mensajes = try await pedir(.datosActuales(pid: pid), protocolo) else {
            return nil
        }
        for mensaje in mensajes.sorted(by: { $0.ecu < $1.ecu }) {
            if let datos = try? DecodificadorPID.datos(mensaje, pid: pid), let valor = try? decodificar(datos) {
                return valor
            }
        }
        return nil
    }

    /// El valor más alto que da cualquier centralita para un PID. Nil si ninguna lo da.
    private func maximo<Valor: Comparable>(
        pid: UInt8,
        _ protocolo: Protocolo,
        _ decodificar: ([UInt8]) throws(ErrorRespuesta) -> Valor
    ) async throws(ErrorEscaner) -> Valor? {
        guard let mensajes = try await pedir(.datosActuales(pid: pid), protocolo) else { return nil }
        var valores: [Valor] = []
        for mensaje in mensajes {
            if let datos = try? DecodificadorPID.datos(mensaje, pid: pid), let valor = try? decodificar(datos) {
                valores.append(valor)
            }
        }
        return valores.max()
    }

    /// Trama 0 del servicio 02, de la centralita principal que la tenga. El PID 02 dice qué código la guardó;
    /// con 0x0000 no hay trama. Es un extra: si el adaptador no entiende la petición, el escaneo sigue sin ella.
    private func datosCongelados(_ protocolo: Protocolo) async throws(ErrorEscaner) -> DatosCongelados? {
        var origen: (ecu: String, codigo: CodigoAveria)?
        for mensaje in try await pedirCongelado(0x02, protocolo).sorted(by: { $0.ecu < $1.ecu }) {
            if let datos = try? DecodificadorPID.datosCongelados(mensaje, pid: 0x02, trama: 0), datos.count >= 2,
               let codigo = CodigoAveria(datos[0], datos[1]) {
                origen = (mensaje.ecu, codigo)
                break
            }
        }
        guard let origen else { return nil }
        let carga = try await leerCongelado(0x04, origen.ecu, protocolo, DecodificadorPID.cargaMotor)
        let temperatura = try await leerCongelado(0x05, origen.ecu, protocolo, DecodificadorPID.temperaturaRefrigerante)
        let revoluciones = try await leerCongelado(0x0C, origen.ecu, protocolo, DecodificadorPID.revoluciones)
        let velocidad = try await leerCongelado(0x0D, origen.ecu, protocolo, DecodificadorPID.velocidad)
        return DatosCongelados(
            ecu: origen.ecu,
            codigo: origen.codigo,
            lectura: LecturaMotor(carga: carga, temperatura: temperatura, revoluciones: revoluciones, velocidad: velocidad)
        )
    }

    /// Un dato congelado de una centralita concreta: mezclar los de varias daría un momento que no existió.
    private func leerCongelado<Valor>(
        _ pid: UInt8,
        _ ecu: String,
        _ protocolo: Protocolo,
        _ decodificar: ([UInt8]) throws(ErrorRespuesta) -> Valor
    ) async throws(ErrorEscaner) -> Valor? {
        for mensaje in try await pedirCongelado(pid, protocolo) where mensaje.ecu == ecu {
            if let datos = try? DecodificadorPID.datosCongelados(mensaje, pid: pid, trama: 0), let valor = try? decodificar(datos) {
                return valor
            }
        }
        return nil
    }

    private func pedirCongelado(_ pid: UInt8, _ protocolo: Protocolo) async throws(ErrorEscaner) -> [MensajeECU] {
        do throws(ErrorEscaner) {
            return try await pedir(.datosCongelados(pid: pid, trama: 0), protocolo) ?? []
        } catch {
            guard error == .comunicacion else { throw error }
            return []
        }
    }

    private func codigos(_ comando: Comando, servicio: UInt8, _ protocolo: Protocolo) async throws(ErrorEscaner) -> [CodigosDeECU]? {
        guard let mensajes = try await pedir(comando, protocolo) else { return nil }
        do {
            return try LectorCodigos.codigos(mensajes, servicio: servicio, protocolo: protocolo)
        } catch {
            throw ErrorEscaner.comunicacion
        }
    }

    // MARK: - Canal

    /// Mensajes de las centralitas que responden, o nil si ninguna lo hace (NO DATA).
    private func pedir(_ comando: Comando, _ protocolo: Protocolo) async throws(ErrorEscaner) -> [MensajeECU]? {
        switch try await lineas(comando, tiempo: tiempos.peticion, reintentos: tiempos.reintentos) {
        case .success(let lineasDatos):
            let mensajes: [MensajeECU]
            do {
                mensajes = try Ensamblador.mensajes(lineasDatos, protocolo: protocolo)
            } catch {
                throw ErrorEscaner.comunicacion
            }
            // Una respuesta negativa (7F servicio motivo) es una centralita que no admite la petición:
            // se descarta como un NO DATA, sin abortar el escaneo.
            let validos = mensajes.filter { $0.datos.first != 0x7F }
            return validos.isEmpty ? nil : validos
        case .failure(.sinDatos):
            return nil
        case .failure(.noConecta):
            throw ErrorEscaner.sinContacto
        case .failure:
            throw ErrorEscaner.comunicacion
        }
    }

    /// Líneas de datos de un comando OBD-II, con reintentos ante errores pasajeros.
    private func lineas(_ comando: Comando, tiempo: Duration, reintentos: Int) async throws(ErrorEscaner) -> Result<[String], ErrorELM> {
        var ultimo = ErrorELM.sinRespuesta
        for _ in 0...max(0, reintentos) {
            let (texto, bruto) = try await enviar(comando, tiempo: tiempo)
            do {
                return .success(try RespuestaELM.lineasDeDatos(bruto, comandoEnviado: texto))
            } catch {
                ultimo = error
                switch error {
                case .errorBus, .bufferLleno, .respuestaInvalida, .sinRespuesta:
                    continue
                default:
                    return .failure(error)
                }
            }
        }
        return .failure(ultimo)
    }

    /// Respuesta de un comando AT, o el error que escribió el adaptador.
    private func at(_ comando: Comando, tiempo: Duration? = nil) async throws(ErrorEscaner) -> Result<String, ErrorELM> {
        let (texto, bruto) = try await enviar(comando, tiempo: tiempo ?? tiempos.comandoAT)
        do {
            return .success(try RespuestaELM.textoAT(bruto, comandoEnviado: texto))
        } catch {
            return .failure(error)
        }
    }

    private func atObligatorio(_ comando: Comando, tiempo: Duration? = nil) async throws(ErrorEscaner) -> String {
        switch try await at(comando, tiempo: tiempo) {
        case .success(let texto):
            return texto
        case .failure:
            throw ErrorEscaner.adaptadorNoCompatible
        }
    }

    /// Autoriza el comando, lo envía y devuelve el texto enviado y la respuesta en bruto.
    private func enviar(_ comando: Comando, tiempo: Duration) async throws(ErrorEscaner) -> (String, String) {
        if Task.isCancelled { throw ErrorEscaner.cancelado }
        let autorizado: ComandoAutorizado
        do {
            autorizado = try ListaBlanca.autorizar(comando, ahora: reloj())
        } catch {
            throw ErrorEscaner.listaBlanca(error)
        }
        do {
            let bruto = try await canal.enviar(autorizado, tiempoMaximo: tiempo)
            return (autorizado.texto, bruto)
        } catch {
            switch error {
            case .tiempoAgotado: throw ErrorEscaner.adaptadorNoResponde
            case .desconectado: throw ErrorEscaner.desconectado
            case .respuestaDemasiadoLarga: throw ErrorEscaner.comunicacion
            }
        }
    }
}
