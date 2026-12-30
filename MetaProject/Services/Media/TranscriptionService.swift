import Foundation
import Speech

/// Transcripción de archivos de audio (o de la pista de audio de un vídeo) con Apple Speech,
/// siempre en el dispositivo: si el idioma no admite reconocimiento local, falla en lugar de usar la red.
nonisolated final class TranscriptionService: Sendable {
    enum Failure: LocalizedError {
        case notAuthorized
        case unavailable(String)
        case onDeviceUnsupported(String)

        var errorDescription: String? {
            switch self {
            case .notAuthorized: "Falta el permiso de reconocimiento de voz. Concédelo en Ajustes."
            case .unavailable(let l): "El reconocimiento de voz no está disponible para «\(l)»."
            case .onDeviceUnsupported(let l): "«\(l)» no se puede transcribir en el dispositivo. Prueba con otro idioma."
            }
        }
    }

    /// Idiomas ofrecidos que admiten reconocimiento sin red en este iPhone.
    static func availableLocales() -> [Locale] {
        let candidates = ["es-ES", "es-MX", "en-US", "en-GB", "fr-FR", "de-DE", "it-IT", "pt-PT", "pt-BR", "ca-ES"]
        return candidates.map(Locale.init(identifier:)).filter { SFSpeechRecognizer(locale: $0)?.supportsOnDeviceRecognition == true }
    }

    /// Idioma inicial: el del dispositivo si está disponible; si no, el primero disponible.
    static func defaultLocale() -> Locale {
        let all = availableLocales()
        let current = Locale.current.language.languageCode?.identifier
        return all.first { $0.language.languageCode?.identifier == current } ?? all.first ?? Locale(identifier: "es-ES")
    }

    func transcribe(url: URL, locale: Locale, onPartial: @escaping @Sendable (String) -> Void) async throws -> String {
        guard await Self.authorize() else { throw Failure.notAuthorized }
        let name = locale.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else { throw Failure.unavailable(name) }
        guard recognizer.supportsOnDeviceRecognition else { throw Failure.onDeviceUnsupported(name) }

        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true

        let box = TaskBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
                let task = recognizer.recognitionTask(with: request) { result, error in
                    if let result {
                        let text = result.bestTranscription.formattedString
                        box.setLast(text)
                        onPartial(text)
                        if result.isFinal { box.finish(cont, .success(text)); return }
                    }
                    if let error {
                        // «Sin voz detectada» u otro cierre tras haber reconocido algo: se conserva lo obtenido.
                        let partial = box.last
                        let code = (error as NSError).code
                        if !partial.isEmpty || code == 1110 || code == 203 { box.finish(cont, .success(partial)) }
                        else { box.finish(cont, .failure(error)) }
                    }
                }
                box.set(task)
            }
        } onCancel: { box.cancel() }
    }

    private static func authorize() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return true
        case .notDetermined:
            return await withCheckedContinuation { cont in
                SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0 == .authorized) }
            }
        default: return false
        }
    }
}

/// Estado compartido entre el callback de Speech y la cancelación; reanuda la continuación una sola vez.
private nonisolated final class TaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: SFSpeechRecognitionTask?
    private var finished = false
    private var lastText = ""

    var last: String { lock.withLock { lastText } }
    func setLast(_ t: String) { lock.withLock { lastText = t } }
    func set(_ t: SFSpeechRecognitionTask) { lock.withLock { task = t } }
    func cancel() { lock.withLock { task }?.cancel() }

    func finish(_ cont: CheckedContinuation<String, Error>, _ result: Result<String, Error>) {
        let first = lock.withLock { () -> Bool in
            guard !finished else { return false }
            finished = true
            return true
        }
        if first { cont.resume(with: result) }
    }
}
