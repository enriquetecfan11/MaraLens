import MWDATCore
import SwiftUI
import UIKit

extension RegistrationState {
    /// Texto legible del estado de registro.
    var displayText: String {
        switch self {
        case .unavailable: return "No disponible"
        case .available: return "Sin registrar"
        case .registering: return "Registrando…"
        case .registered: return "Registrado"
        @unknown default: return "Desconocido"
        }
    }
}

extension UIImage {
    /// Resolución real en píxeles, p. ej. "720×1280".
    var pixelSizeText: String {
        "\(Int(size.width * scale))×\(Int(size.height * scale))"
    }
}

/// «es_ES» -> «Español (España)». Siempre en español, con la primera letra en mayúscula.
func localizedLanguageName(_ identifier: String) -> String {
    let normalized = identifier.replacingOccurrences(of: "_", with: "-")
    let name = Locale(identifier: "es_ES").localizedString(forIdentifier: normalized) ?? identifier
    return name.prefix(1).uppercased() + name.dropFirst()
}

extension DeviceType {
    var displayName: String {
        switch self {
        case .rayBanMeta: return "Ray-Ban Meta"
        case .oakleyMetaHSTN: return "Oakley Meta HSTN"
        case .oakleyMetaVanguard: return "Oakley Meta Vanguard"
        case .metaRayBanDisplay: return "Meta Ray-Ban Display"
        case .rayBanMetaOptics: return "Ray-Ban Meta Optics"
        case .metaGlasses: return "Gafas Meta"
        case .unknown: return "Gafas Meta"
        @unknown default: return "Gafas Meta"
        }
    }
}

// MARK: - Estados del dispositivo (Meta DAT)

extension LinkState {
    var displayText: String {
        switch self {
        case .connected: return "Conectadas"
        case .connecting: return "Conectando…"
        case .disconnected: return "Desconectadas"
        @unknown default: return "No disponible"
        }
    }
}

extension ChargingState {
    var displayText: String? {
        switch self {
        case .charging: return "Cargando"
        case .notCharging: return "Sin cargar"
        case .unknown: return nil
        @unknown default: return nil
        }
    }
}

extension DonState {
    var displayText: String? {
        switch self {
        case .donned: return "Puestas"
        case .doffed: return "Sin ponerse"
        case .unknown: return nil
        @unknown default: return nil
        }
    }
}

extension HingeState {
    var displayText: String? {
        switch self {
        case .open: return "Abiertas"
        case .closed: return "Plegadas"
        case .unknown: return nil
        @unknown default: return nil
        }
    }
}

extension ThermalLevel {
    var displayText: String? {
        switch self {
        case .none: return "Normal"
        case .light: return "Ligero"
        case .moderate: return "Moderado"
        case .severe: return "Alto"
        case .critical: return "Crítico"
        case .emergency: return "Emergencia"
        case .shutdown: return "Apagado"
        case .unknown: return nil
        @unknown default: return nil
        }
    }
}

extension Compatibility {
    var displayText: String? {
        switch self {
        case .compatible: return "Compatible"
        case .deviceUpdateRequired: return "Requiere actualizar las gafas"
        case .sdkUpdateRequired: return "Requiere actualizar Mara Lens"
        case .undefined: return nil
        @unknown default: return nil
        }
    }
}
