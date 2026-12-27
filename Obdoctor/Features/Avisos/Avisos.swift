import Foundation
import Garaje
import UserNotifications

/// Las notificaciones locales de la ITV y los recordatorios. Solo las que el usuario ha pedido.
enum Avisos {
    /// Ajuste del usuario. El permiso de iOS se pide al activarlo, nunca al arrancar.
    static let claveActivados = "avisosActivados"

    static func pedirPermiso() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Deja programados exactamente los avisos que salen del garaje.
    static func reprogramar(garaje: Garaje, pro: Bool) async {
        let activados = UserDefaults.standard.bool(forKey: claveActivados)
        let avisos = activados ? PlanAvisos.avisos(garaje: garaje, hoy: Date(), pro: pro) : []
        await programar(avisos)
    }

    private nonisolated static func programar(_ avisos: [AvisoProgramado]) async {
        let centro = UNUserNotificationCenter.current()
        centro.removeAllPendingNotificationRequests()
        for aviso in avisos {
            let contenido = UNMutableNotificationContent()
            contenido.title = titulo(aviso)
            contenido.body = cuerpo(aviso)
            contenido.sound = .default
            let momento = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: aviso.cuando)
            let disparo = UNCalendarNotificationTrigger(dateMatching: momento, repeats: false)
            try? await centro.add(UNNotificationRequest(identifier: aviso.id, content: contenido, trigger: disparo))
        }
    }

    private nonisolated static func titulo(_ aviso: AvisoProgramado) -> String {
        switch aviso.motivo {
        case .itv: String(localized: "ITV de \(aviso.cocheNombre)")
        case .recordatorio(let tipo, _, _): String(localized: "\(tipo.nombre): \(aviso.cocheNombre)")
        }
    }

    private nonisolated static func cuerpo(_ aviso: AvisoProgramado) -> String {
        switch aviso.motivo {
        case .itv(let fecha, let estimada, _):
            estimada
                ? String(localized: "Hacia el \(fecha.formatted(date: .long, time: .omitted)). Mira la fecha exacta en la tarjeta ITV.")
                : String(localized: "Caduca el \(fecha.formatted(date: .long, time: .omitted)).")
        case .recordatorio(_, let nota, let fecha):
            nota.isEmpty ? String(localized: "Toca el \(fecha.formatted(date: .long, time: .omitted)).") : nota
        }
    }
}

extension TipoRecordatorio {
    nonisolated var nombre: String {
        switch self {
        case .aceite: String(localized: "Aceite y filtros")
        case .revision: String(localized: "Revisión")
        case .seguro: String(localized: "Seguro")
        case .impuesto: String(localized: "Impuesto de circulación")
        case .otro: String(localized: "Recordatorio")
        }
    }
}
