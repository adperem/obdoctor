import Foundation
import Testing
@testable import ObdNucleo

@Suite("Lista blanca de comandos")
struct ListaBlancaTests {
    let ahora = Date(timeIntervalSince1970: 1_800_000_000)
    let p0420 = CodigoAveria(texto: "P0420")!

    @Test(arguments: [
        (Comando.reiniciar, "ATZ"),
        (.ecoDesactivado, "ATE0"),
        (.saltosDeLineaDesactivados, "ATL0"),
        (.espaciosActivados, "ATS1"),
        (.cabecerasActivadas, "ATH1"),
        (.protocoloAutomatico, "ATSP0"),
        (.describirProtocoloNumero, "ATDPN"),
        (.version, "ATI"),
        (.tensionBateria, "ATRV"),
        (.datosActuales(pid: 0x0C), "010C"),
        (.datosCongelados(pid: 0x02, trama: 0x00), "020200"),
        (.codigosAlmacenados, "03"),
        (.codigosPendientes, "07"),
        (.codigosPermanentes, "0A"),
        (.informacionVehiculo(pid: 0x02), "0902"),
    ])
    func losComandosDeLecturaSalenTalCual(comando: Comando, esperado: String) throws {
        #expect(try ListaBlanca.textoParaEnviar(comando, ahora: ahora) == esperado)
        #expect(ListaBlanca.permite(esperado))
    }

    @Test(arguments: [
        "04",          // borrar sin confirmación
        "14FF00",      // UDS: borrar información de diagnóstico
        "2EF190",      // UDS: escribir datos por identificador
        "2F",          // UDS: control de entradas y salidas
        "3101",        // UDS: rutinas
        "08",          // servicio 08: control de sistemas del coche
        "0801",
        "ATPP0CSV23",  // escribe en la memoria del adaptador
        "ATWS",
        "ATMA",        // monitoriza todo el bus
        "010C0D",      // longitud que no corresponde al servicio 01
        "",
        "ZZ",
    ])
    func rechazaLoQueNoEsLectura(texto: String) {
        #expect(!ListaBlanca.permite(texto))
    }

    @Test func aceptaEspaciosYMinusculas() {
        #expect(ListaBlanca.permite("01 0c"))
        #expect(ListaBlanca.permite("at z"))
    }

    @Test func borrarConConfirmacionRecienteSale() throws {
        let confirmacion = ConfirmacionBorrado(momento: ahora, codigosMostrados: [p0420])
        let texto = try ListaBlanca.textoParaEnviar(.borrarCodigos(confirmacion), ahora: ahora.addingTimeInterval(10))
        #expect(texto == "04")
    }

    @Test func borrarConConfirmacionCaducadaNoSale() {
        let confirmacion = ConfirmacionBorrado(momento: ahora, codigosMostrados: [p0420])
        #expect(throws: ErrorListaBlanca.confirmacionCaducada) {
            try ListaBlanca.textoParaEnviar(.borrarCodigos(confirmacion), ahora: ahora.addingTimeInterval(61))
        }
    }

    @Test func borrarConConfirmacionDelFuturoNoSale() {
        let confirmacion = ConfirmacionBorrado(momento: ahora, codigosMostrados: [p0420])
        #expect(throws: ErrorListaBlanca.confirmacionCaducada) {
            try ListaBlanca.textoParaEnviar(.borrarCodigos(confirmacion), ahora: ahora.addingTimeInterval(-1))
        }
    }

    @Test func borrarSinCodigosNoSale() {
        let confirmacion = ConfirmacionBorrado(momento: ahora, codigosMostrados: [])
        #expect(throws: ErrorListaBlanca.sinCodigosQueBorrar) {
            try ListaBlanca.textoParaEnviar(.borrarCodigos(confirmacion), ahora: ahora)
        }
    }
}
