import ImageIO
import SwiftUI

/// Estado de la sección Visión IA. Orquesta el análisis; el trabajo pesado vive en `VisionService`.
@Observable
final class VisionViewModel {
    enum Source { case glasses, library }

    enum Phase {
        case idle
        case waitingForGlasses
        case ready
        case analyzing
        case done(ImageAnalysis)
        case failed(String)
    }

    private(set) var image: UIImage?
    private(set) var source: Source?
    private(set) var phase: Phase = .idle

    private let service: any ImageAnalyzing
    private var task: Task<Void, Never>?

    init(service: any ImageAnalyzing = VisionService()) {
        self.service = service
    }

    var isAnalyzing: Bool { if case .analyzing = phase { true } else { false } }
    var isWaitingForGlasses: Bool { if case .waitingForGlasses = phase { true } else { false } }
    var analysis: ImageAnalysis? { if case .done(let a) = phase { a } else { nil } }

    // MARK: - Origen de la imagen

    /// Marca que se espera una foto de las gafas (la captura la dispara la cámara compartida).
    func beginGlassesCapture() {
        cancel()
        phase = .waitingForGlasses
    }

    func cancelGlassesCapture() {
        if isWaitingForGlasses { phase = image == nil ? .idle : .ready }
    }

    /// Llega una foto de las gafas; solo se usa si se estaba esperando.
    func receiveGlassesPhoto(_ photo: UIImage) {
        guard isWaitingForGlasses else { return }
        set(photo, from: .glasses)
    }

    func select(_ photo: UIImage) { set(photo, from: .library) }

    private func set(_ photo: UIImage, from source: Source) {
        cancel()
        image = photo
        self.source = source
        phase = .ready
    }

    func clear() {
        cancel()
        image = nil
        source = nil
        phase = .idle
    }

    // MARK: - Análisis

    func analyze() {
        guard let image, !isAnalyzing else { return }
        phase = .analyzing
        DebugConsole.post("análisis iniciado (\(service.providerName))", "vision")
        task = Task { [service] in
            do {
                guard let cgImage = await Self.prepare(image) else {
                    phase = .failed("No se pudo leer la imagen.")
                    return
                }
                let result = try await service.analyze(cgImage, orientation: .up)
                try Task.checkCancellation()
                DebugConsole.post("análisis completado en \(result.duration.formatted()): \(result.scene.count) escena, \(result.objects.count) objetos, \(result.text.count) textos, \(result.codes.count) códigos, categorías con fallo: \(result.failures.count)", "vision", level: result.failures.isEmpty ? .info : .warning)
                phase = result.allFailed
                    ? .failed(result.failures.values.first ?? "El análisis no se pudo completar.")
                    : .done(result)
            } catch is CancellationError {
                DebugConsole.post("análisis cancelado", "vision")
                // La imagen cambió o se canceló: no se toca el estado.
            } catch {
                DebugConsole.post("análisis fallido: \(error.localizedDescription)", "vision", level: .error)
                phase = .failed(error.localizedDescription)
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        if isAnalyzing { phase = image == nil ? .idle : .ready }
    }

    /// Imagen derecha (sin orientación EXIF) y como mucho 2048 px, preparada fuera del hilo principal.
    @concurrent
    private static func prepare(_ image: UIImage, maxSide: CGFloat = 2048) async -> CGImage? {
        let size = image.size
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        guard target.width > 0, target.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }.cgImage
    }
}
