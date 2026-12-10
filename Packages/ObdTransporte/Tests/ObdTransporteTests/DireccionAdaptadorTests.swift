import ObdTransporte
import Testing

@Suite("Dirección del adaptador Wi-Fi")
struct DireccionAdaptadorTests {
    @Test func laDeSiempre() {
        #expect(DireccionAdaptador.porDefecto.ip == "192.168.0.10")
        #expect(DireccionAdaptador.porDefecto.puerto == 35000)
        #expect(DireccionAdaptador(ip: "192.168.0.10", puerto: 35000) == .porDefecto)
    }

    @Test(arguments: ["10.0.0.5", "172.16.0.1", "172.31.255.254", "192.168.1.20", " 192.168.0.10 "])
    func admiteIPv4Privadas(ip: String) {
        #expect(DireccionAdaptador(ip: ip, puerto: 35000) != nil)
    }

    @Test(arguments: [
        "8.8.8.8", "172.15.0.1", "172.32.0.1", "127.0.0.1", "169.254.1.1", "100.64.0.1", "0.0.0.0",
        "192.168.0.0", "192.168.0.255", "255.255.255.255",
        "192.168.0", "192.168.0.10.1", "192.168..10", "192.168.0.256", "192.168.0.010", "192.168.0.-1",
        "192.168.0.1a", "١٩٢.168.0.10", "", "localhost", "fe80::1", "obd.local",
    ])
    func rechazaLoQueNoEsUnaIPv4Privada(ip: String) {
        #expect(DireccionAdaptador(ip: ip, puerto: 35000) == nil)
    }

    @Test(arguments: [0, -1, 65536])
    func rechazaPuertosInvalidos(puerto: Int) {
        #expect(DireccionAdaptador(ip: "192.168.0.10", puerto: puerto) == nil)
    }

    @Test func seMuestraConElPuerto() {
        #expect(DireccionAdaptador.porDefecto.description == "192.168.0.10:35000")
    }
}
