import Foundation
import MWDATCore
import MWDATSpeech
import Observation

/// Transcripción de voz con el micrófono de las gafas.
/// Capacidad experimental: hay que habilitar Speech para la app en el Wearables Developer Center.
@Observable
@MainActor
final class SpeechMonitor {
    private(set) var isListening = false
    /// Texto provisional que aún se está reconociendo.
    private(set) var partial = ""
    /// Frases ya reconocidas (últimas 20).
    private(set) var lines: [String] = []
    private(set) var locale: String?
    /// Último error de la capacidad, para mostrarlo en la pantalla (se borra al iniciar de nuevo).
    private(set) var lastError: String?
    @ObservationIgnored var onEvent: (String) -> Void = { _ in }

    @ObservationIgnored private var speech: Speech?
    @ObservationIgnored private let tokens = ListenerTokenBag()

    /// Speech se añade con la sesión en `.started` y con el permiso de micrófono ya concedido.
    func start(session: DeviceSession) {
        guard speech == nil else { return }
        lastError = nil
        do {
            guard let newSpeech = try session.addSpeech() else {
                lastError = "La voz no está disponible en esta sesión."
                onEvent("voz: no disponible (addSpeech devolvió nil)")
                return
            }
            speech = newSpeech
            // Listeners ANTES de start() para no perder el estado inicial ni los errores.
            newSpeech.transcriptionPublisher.listen { [weak self] result in
                Task { @MainActor [weak self] in self?.handle(result) }
            }.store(in: tokens)
            newSpeech.localePublisher.listen { [weak self] locale in
                Task { @MainActor [weak self] in self?.locale = locale }
            }.store(in: tokens)
            newSpeech.statePublisher.listen { [weak self] state in
                Task { @MainActor [weak self] in self?.onEvent("voz: \(state)") }
            }.store(in: tokens)
            newSpeech.errorPublisher.listen { [weak self] error in
                Task { @MainActor [weak self] in
                    self?.lastError = "\(error)"
                    self?.onEvent("voz error: \(error)")
                }
            }.store(in: tokens)
            newSpeech.start()
            isListening = true
        } catch {
            lastError = "No se pudo activar la voz: \(error)"
            onEvent("voz: no se pudo activar (\(error))")
        }
    }

    /// Cancela los listeners antes de quitar la capacidad (quitarla es terminal).
    func stop(session: DeviceSession?) {
        tokens.clear()
        if let speech {
            speech.stop()
            try? session?.removeSpeech()
        }
        speech = nil
        isListening = false
        partial = ""
    }

    private func handle(_ result: TranscriptionResult) {
        // La confianza puede ser -1 (no disponible): no descartamos por eso.
        if result.isFinal {
            lines.append(result.text)
            if lines.count > 20 { lines.removeFirst() }
            partial = ""
        } else {
            partial = result.text
        }
    }
}
