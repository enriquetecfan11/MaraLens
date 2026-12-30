import Foundation

nonisolated enum MediaKind: String, Codable, CaseIterable, Sendable {
    case photo, video, audio

    var fileExtension: String {
        switch self {
        case .photo: "jpg"
        case .video: "mov"
        case .audio: "m4a"
        }
    }
}

/// Elemento de la biblioteca. Los metadatos se guardan en el índice; el archivo vive en disco.
nonisolated struct MediaItem: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let kind: MediaKind
    let fileName: String
    let createdAt: Date
    var byteSize: Int64
    var width: Int?
    var height: Int?
    /// Segundos. Nil en fotos.
    var duration: Double?
    /// Solo vídeos: si el archivo lleva pista de audio.
    var hasAudio: Bool?
    /// Transcripción generada en el dispositivo y su idioma (BCP 47).
    var transcript: String?
    var transcriptLocale: String?

    var resolutionText: String? {
        guard let width, let height else { return nil }
        return "\(width) × \(height)"
    }
}

nonisolated enum MediaError: LocalizedError {
    case noSpace
    case notStreaming
    case alreadyRecording
    case noFrames
    case writerFailed(String)
    case glassesMicrophoneUnavailable
    case microphonePermissionDenied
    case audioBusy(String)
    case unreadable

    var errorDescription: String? {
        switch self {
        case .noSpace: "No hay espacio suficiente para grabar."
        case .notStreaming: "Inicia el vídeo en directo para poder grabar."
        case .alreadyRecording: "Ya hay una grabación en curso."
        case .noFrames: "No llegaron fotogramas del vídeo: no se guardó la grabación."
        case .writerFailed(let m): "Error al escribir el vídeo: \(m)"
        case .glassesMicrophoneUnavailable:
            "No se detecta el micrófono de las gafas. Comprueba que están conectadas por Bluetooth."
        case .microphonePermissionDenied: "Falta el permiso de micrófono. Concédelo en Ajustes."
        case .audioBusy(let m): m
        case .unreadable: "No se pudo leer el archivo."
        }
    }
}
