import ObdTransporte
import SwiftUI

/// Conexión con un adaptador Wi-Fi. La dirección es editable porque ningún fabricante la documenta;
/// casi todos usan 192.168.0.10 y el puerto 35000.
struct WiFiView: View {
    @Environment(SesionDiagnostico.self) private var sesion
    @Environment(\.dismiss) private var cerrar

    @AppStorage("wifi.ip") private var ip = DireccionAdaptador.porDefecto.ip
    @AppStorage("wifi.puerto") private var puerto = Int(DireccionAdaptador.porDefecto.puerto)

    var body: some View {
        Form {
            Section {
                Text("1. Abre Ajustes, Wi-Fi, y únete a la red del adaptador (suele llamarse WiFi_OBDII o parecido).")
                Text("2. Vuelve aquí y pulsa Conectar.")
            } header: {
                Text("Antes de conectar")
            }

            Section {
                if sesion.fase == .conectando {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Conectando…")
                    }
                    .accessibilityElement(children: .combine)
                } else {
                    Button("Conectar") {
                        Task { await sesion.conectarWiFi(ip: ip, puerto: puerto) }
                    }
                    .font(.headline)
                    .disabled(sesion.fase != .inactiva)
                }
            }

            Section {
                LabeledContent("Dirección") {
                    TextField("192.168.0.10", text: $ip)
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                }
                LabeledContent("Puerto") {
                    TextField("35000", value: $puerto, format: .number.grouping(.never))
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                }
                Button("Restablecer valores") {
                    ip = DireccionAdaptador.porDefecto.ip
                    puerto = Int(DireccionAdaptador.porDefecto.puerto)
                }
            } header: {
                Text("Avanzado")
            } footer: {
                Text("Es la dirección del adaptador, no la de tu iPhone. Solo cámbiala si las instrucciones del adaptador dicen otra.")
            }

            Section("Si no conecta") {
                Text("Comprueba que sigues en la red del adaptador y no en la de casa: el iPhone a veces vuelve solo a otra red.")
                Text("Si en Ajustes, Wi-Fi, la red del adaptador sale marcada pero sin el icono de Wi-Fi arriba, el iPhone la ignora porque no tiene internet. Apaga los datos móviles mientras usas el adaptador.")
                Text("El adaptador solo admite un teléfono o una app a la vez. Cierra otras apps de diagnóstico.")
                Text("Obdoctor necesita permiso de red local: Ajustes, Privacidad y seguridad, Red local.")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .navigationTitle("Wi-Fi")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: sesion.fase) { _, fase in
            if fase == .conectada { cerrar() }
        }
    }
}
