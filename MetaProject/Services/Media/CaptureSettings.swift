import Foundation
import MWDATCamera

/// Ajustes de captura persistentes. Los de vídeo se aplican al próximo arranque del streaming;
/// los de foto, a la siguiente captura.
@Observable
final class CaptureSettings {
    enum VideoResolution: String, CaseIterable, Identifiable {
        case low, medium, high
        var id: String { rawValue }
        var sdk: StreamingResolution {
            switch self {
            case .low: .low
            case .medium: .medium
            case .high: .high
            }
        }
        var title: String {
            switch self {
            case .low: "Baja"
            case .medium: "Media"
            case .high: "Alta"
            }
        }
        /// Tamaño real que reporta el SDK.
        var sizeText: String {
            let s = sdk.videoFrameSize
            return "\(s.width) × \(s.height)"
        }
    }

    enum PhotoResolution: String, CaseIterable, Identifiable {
        case small, medium, large, full
        var id: String { rawValue }
        var sdk: MWDATCamera.PhotoResolution {
            switch self {
            case .small: .small
            case .medium: .medium
            case .large: .large
            case .full: .full
            }
        }
        var title: String {
            switch self {
            case .small: "Pequeña"
            case .medium: "Media"
            case .large: "Grande"
            case .full: "Completa"
            }
        }
    }

    enum PhotoQuality: String, CaseIterable, Identifiable {
        case low, medium, high
        var id: String { rawValue }
        var sdk: MWDATCamera.PhotoQuality {
            switch self {
            case .low: .low
            case .medium: .medium
            case .high: .high
            }
        }
        var title: String {
            switch self {
            case .low: "Baja"
            case .medium: "Media"
            case .high: "Alta"
            }
        }
    }

    enum LivePhotoFormat: String, CaseIterable, Identifiable {
        case jpeg, heic
        var id: String { rawValue }
        var sdk: PhotoCaptureFormat { self == .jpeg ? .jpeg : .heic }
        var title: String { self == .jpeg ? "JPEG" : "HEIC" }
    }

    /// Cómo se hace una foto cuando no hay vídeo en directo.
    enum PhotoMode: String, CaseIterable, Identifiable {
        /// Abre el stream un momento, hace la foto con él y lo cierra. Rápido y fiable.
        case viaStream
        /// Cámara de foto independiente del SDK: permite elegir resolución y calidad, pero puede agotar el tiempo.
        case direct
        var id: String { rawValue }
        var title: String { self == .viaStream ? "Rápida (vía vídeo)" : "Directa (resolución y calidad)" }
    }

    static let frameRates = [15, 24, 30]

    // Los valores por defecto reproducen el comportamiento anterior a Media Center.
    var videoResolution: VideoResolution { didSet { save(videoResolution.rawValue, "videoResolution") } }
    var frameRate: Int { didSet { save(frameRate, "frameRate") } }
    var photoMode: PhotoMode { didSet { save(photoMode.rawValue, "photoMode") } }
    var photoResolution: PhotoResolution { didSet { save(photoResolution.rawValue, "photoResolution") } }
    var photoQuality: PhotoQuality { didSet { save(photoQuality.rawValue, "photoQuality") } }
    var livePhotoFormat: LivePhotoFormat { didSet { save(livePhotoFormat.rawValue, "livePhotoFormat") } }
    /// Experimental: el SDK marca el audio del stream como «solo desarrollo y beta».
    var recordAudioWithVideo: Bool { didSet { save(recordAudioWithVideo, "recordAudioWithVideo") } }

    @ObservationIgnored private let defaults = UserDefaults.standard
    private static let prefix = "capture."

    init() {
        let d = UserDefaults.standard
        func raw<T: RawRepresentable>(_ key: String, _ fallback: T) -> T where T.RawValue == String {
            d.string(forKey: Self.prefix + key).flatMap(T.init(rawValue:)) ?? fallback
        }
        videoResolution = raw("videoResolution", .low)
        let fps = d.integer(forKey: Self.prefix + "frameRate")
        frameRate = Self.frameRates.contains(fps) ? fps : 24
        photoMode = raw("photoMode", .viaStream)
        photoResolution = raw("photoResolution", .full)
        photoQuality = raw("photoQuality", .high)
        livePhotoFormat = raw("livePhotoFormat", .jpeg)
        recordAudioWithVideo = d.bool(forKey: Self.prefix + "recordAudioWithVideo")
    }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: Self.prefix + key)
        DebugConsole.post("ajuste: \(key) = \(value)", "botón")
    }

    /// Configuración del stream. Siempre HEVC (hvc1) para poder grabar sin recodificar.
    func streamConfiguration() -> StreamConfiguration {
        if recordAudioWithVideo {
            return StreamConfiguration(
                videoCodec: .hvc1,
                audioCodec: .pcm(sampleRate: .rate16000, numberOfChannels: 1),
                resolution: videoResolution.sdk,
                frameRate: UInt(frameRate)
            )
        }
        return StreamConfiguration(videoCodec: .hvc1, resolution: videoResolution.sdk, frameRate: UInt(frameRate))
    }
}
