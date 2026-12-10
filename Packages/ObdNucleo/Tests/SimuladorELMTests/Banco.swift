import Foundation
import ObdNucleo
import SimuladorELM
import Testing

/// Banco de pruebas que sigue el camino de la app: lista blanca, adaptador simulado, limpieza de la
/// respuesta y ensamblado de tramas.
struct Banco {
    var simulador: SimuladorELM327
    var protocolo: Protocolo?
    let ahora = Date(timeIntervalSince1970: 1_800_000_000)

    init(_ coche: CocheSimulado) {
        simulador = SimuladorELM327(coche: coche)
    }

    /// Secuencia de arranque: reinicio, configuración, primera petición (que busca el protocolo) y ATDPN.
    /// Devuelve la versión que declara el adaptador.
    @discardableResult
    mutating func iniciar() throws -> String {
        let version = try at(.reiniciar)
        let configuracion: [Comando] = [
            .ecoDesactivado, .saltosDeLineaDesactivados, .espaciosDesactivados, .cabecerasActivadas, .protocoloAutomatico,
        ]
        for comando in configuracion {
            let respuesta = try at(comando)
            #expect(respuesta == "OK")
        }
        _ = try lineas(.datosActuales(pid: 0x00))
        let dpn = try at(.describirProtocoloNumero)
        protocolo = Protocolo(respuestaDPN: dpn)
        return version
    }

    mutating func at(_ comando: Comando) throws -> String {
        let texto = try ListaBlanca.autorizar(comando, ahora: ahora).texto
        let bruto = simulador.procesar(texto + "\r")
        return try RespuestaELM.textoAT(bruto, comandoEnviado: texto)
    }

    mutating func lineas(_ comando: Comando) throws -> [String] {
        let texto = try ListaBlanca.autorizar(comando, ahora: ahora).texto
        let bruto = simulador.procesar(texto + "\r")
        return try RespuestaELM.lineasDeDatos(bruto, comandoEnviado: texto)
    }

    mutating func mensajes(_ comando: Comando) throws -> [MensajeECU] {
        let lineasDatos = try lineas(comando)
        return try Ensamblador.mensajes(lineasDatos, protocolo: try #require(protocolo))
    }

    mutating func datosPID(_ pid: UInt8) throws -> [UInt8] {
        let respuesta = try mensajes(.datosActuales(pid: pid))
        return try DecodificadorPID.datos(try #require(respuesta.first), pid: pid)
    }

    mutating func codigos(_ comando: Comando, servicio: UInt8) throws -> [CodigosDeECU] {
        let respuesta = try mensajes(comando)
        return try LectorCodigos.codigos(respuesta, servicio: servicio, protocolo: try #require(protocolo))
    }

    mutating func vin() throws -> VIN {
        let respuesta = try mensajes(.informacionVehiculo(pid: 0x02))
        return try LectorVIN.vin(respuesta, protocolo: try #require(protocolo))
    }
}
