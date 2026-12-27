import Foundation

/// Una notificación local que hay que dejar programada.
public struct AvisoProgramado: Sendable, Equatable, Identifiable {
    public enum Motivo: Sendable, Equatable {
        case itv(fecha: Date, estimada: Bool, diasAntes: Int)
        case recordatorio(tipo: TipoRecordatorio, nota: String, fecha: Date)
    }

    public let id: String
    public let cocheNombre: String
    public let cuando: Date
    public let motivo: Motivo
}

/// Qué avisos tocan. Solo los que el usuario ha pedido: la ITV de sus coches y sus recordatorios.
public enum PlanAvisos {
    /// iOS guarda como mucho 64 notificaciones pendientes.
    public static let maximo = 60
    /// Hora a la que llegan: nunca de 22:00 a 8:00.
    public static let hora = 10

    public static func avisos(
        garaje: Garaje,
        hoy: Date,
        pro: Bool,
        calendario: Calendar = .current
    ) -> [AvisoProgramado] {
        var avisos: [AvisoProgramado] = []
        for coche in garaje.coches {
            if let itv = coche.proximaITV(hoy: hoy, calendario: calendario) {
                for dias in pro ? [30, 7] : [7] {
                    guard let cuando = momento(itv.fecha, diasAntes: dias, calendario), cuando > hoy else { continue }
                    avisos.append(AvisoProgramado(
                        id: "itv-\(coche.id.uuidString)-\(dias)",
                        cocheNombre: coche.nombre,
                        cuando: cuando,
                        motivo: .itv(fecha: itv.fecha, estimada: itv.estimada, diasAntes: dias)
                    ))
                }
            }
            guard pro else { continue }
            for recordatorio in coche.recordatorios {
                guard let fecha = recordatorio.fecha,
                      let cuando = momento(fecha, diasAntes: 0, calendario), cuando > hoy
                else { continue }
                avisos.append(AvisoProgramado(
                    id: "rec-\(recordatorio.id.uuidString)",
                    cocheNombre: coche.nombre,
                    cuando: cuando,
                    motivo: .recordatorio(tipo: recordatorio.tipo, nota: recordatorio.nota, fecha: fecha)
                ))
            }
        }
        return Array(avisos.sorted { $0.cuando == $1.cuando ? $0.id < $1.id : $0.cuando < $1.cuando }.prefix(maximo))
    }

    private static func momento(_ fecha: Date, diasAntes: Int, _ calendario: Calendar) -> Date? {
        guard let dia = calendario.date(byAdding: .day, value: -diasAntes, to: fecha) else { return nil }
        return calendario.date(bySettingHour: hora, minute: 0, second: 0, of: dia)
    }
}
