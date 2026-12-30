import AVFoundation
import Foundation
import UIKit

/// Registro de depuración: escribe en la consola de Xcode, una línea por evento y con emoji
/// (por categoría, o ❌ / ⚠️ según la gravedad). No hay consola dentro de la app.
nonisolated enum DebugConsole {
    /// Se puede llamar desde cualquier hilo.
    static func post(_ text: String, _ category: String = "app", level: LogLevel? = nil) {
        let resolved = level ?? guessLevel(text)
        let icon: String
        switch resolved {
        case .error: icon = "❌"
        case .warning: icon = "⚠️"
        case .info: icon = emoji(for: category)
        }
        print("\(timestamp()) \(icon) [\(category)] \(text)")
    }

    /// Pulsación de un botón de la interfaz.
    static func tap(_ name: String) { post("toque: \(name)", "botón") }

    private static func timestamp() -> String {
        let c = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: .now)
        return String(format: "%02d:%02d:%02d.%03d", c.hour ?? 0, c.minute ?? 0, c.second ?? 0, (c.nanosecond ?? 0) / 1_000_000)
    }

    private static func emoji(for category: String) -> String {
        switch category {
        case "cam": "📷"
        case "sdk": "🔌"
        case "gafas": "🕶️"
        case "media": "🎞️"
        case "vision": "👁️"
        case "ui": "🧭"
        case "app": "📱"
        case "audio": "🔊"
        case "inputs": "🎛️"
        case "botón": "🔘"
        case "permisos": "🔐"
        default: "ℹ️"
        }
    }

    private static func guessLevel(_ text: String) -> LogLevel {
        let t = text.lowercased()
        if t.contains("error") || t.contains("falló") || t.contains("fallida") || t.contains("no se pudo") || t.contains("denegado") { return .error }
        if t.contains("aviso") || t.contains("interrump") || t.contains("perdi") || t.contains("memoria") || t.contains("sin respuesta") { return .warning }
        return .info
    }

    // MARK: - Eventos del sistema (ciclo de vida y audio)

    @MainActor private static var observers: [Task<Void, Never>] = []

    @MainActor
    static func startSystemObservers() {
        guard observers.isEmpty else { return }
        let nc = NotificationCenter.default
        func watch(_ name: Notification.Name, _ category: String, _ describe: @escaping @Sendable (Notification) -> String) {
            observers.append(Task {
                for await note in nc.notifications(named: name) { post(describe(note), category) }
            })
        }
        watch(UIApplication.didBecomeActiveNotification, "app") { _ in "app activa" }
        watch(UIApplication.willResignActiveNotification, "app") { _ in "app pasa a inactiva" }
        watch(UIApplication.didEnterBackgroundNotification, "app") { _ in "app en segundo plano" }
        watch(UIApplication.willEnterForegroundNotification, "app") { _ in "app vuelve a primer plano" }
        watch(UIApplication.didReceiveMemoryWarningNotification, "app") { _ in "aviso de memoria" }
        watch(AVAudioSession.routeChangeNotification, "audio") { _ in
            let r = AVAudioSession.sharedInstance().currentRoute
            let ins = r.inputs.map { "\($0.portName) (\($0.portType.rawValue))" }.joined(separator: ", ")
            let outs = r.outputs.map { "\($0.portName) (\($0.portType.rawValue))" }.joined(separator: ", ")
            return "ruta de audio · entrada: \(ins.isEmpty ? "—" : ins) · salida: \(outs.isEmpty ? "—" : outs)"
        }
        watch(AVAudioSession.interruptionNotification, "audio") { note in
            let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            return began ? "interrupción de audio: empieza" : "interrupción de audio: termina"
        }
        post("registro de depuración iniciado", "app")
    }
}
