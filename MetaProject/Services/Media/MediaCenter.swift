import Foundation

/// Fachada de Media Center: une almacenamiento, grabación y reproducción sin conocer Meta DAT ni la interfaz.
/// La captura de fotos y el stream los sigue gestionando `CameraViewModel`, que le entrega los datos.
@Observable
@MainActor
final class MediaCenter {
    let settings = CaptureSettings()
    let store = MediaStore()
    let audio = AudioRecorderService()
    let playback = MediaPlayback()
    /// Recibe los fotogramas desde el hilo del SDK.
    nonisolated let videoRecorder: VideoRecorder

    private(set) var isRecordingVideo = false
    private(set) var recordingStartDate: Date?

    /// Avisos para la interfaz (toast / banner de error).
    @ObservationIgnored var onMessage: (String) -> Void = { _ in }
    @ObservationIgnored var onError: (String) -> Void = { _ in }

    @ObservationIgnored private var pendingVideo: (id: UUID, url: URL)?
    @ObservationIgnored private var pendingAudio: (id: UUID, url: URL)?

    private static let minimumFreeBytes: Int64 = 300 * 1024 * 1024

    init(videoRecorder: VideoRecorder = VideoRecorder()) {
        self.videoRecorder = videoRecorder
        videoRecorder.onFailure = { [weak self] message in
            Task { @MainActor [weak self] in
                self?.onError("La grabación de vídeo se detuvo: \(message)")
                await self?.stopVideoRecording()
            }
        }
        audio.onInterrupted = { [weak self] finished, message in
            guard let self else { return }
            self.onError(message)
            if let finished { self.saveAudio(finished) }
            self.pendingAudio = nil
        }
    }

    var isAudioBusy: Bool { audio.isBusy }

    // MARK: - Espacio

    private func hasFreeSpace() -> Bool {
        let values = try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return (values?.volumeAvailableCapacityForImportantUsage ?? .max) > Self.minimumFreeBytes
    }

    // MARK: - Fotos

    func savePhoto(_ data: Data) {
        Task {
            do { let item = try await store.addPhoto(data: data); DebugConsole.post("media: foto guardada · \(item.resolutionText ?? "?") · \(item.byteSize / 1024) KB", "media") }
            catch { onError("No se pudo guardar la foto en la biblioteca: \(error.localizedDescription)") }
        }
    }

    // MARK: - Vídeo

    func startVideoRecording(isStreaming: Bool, withAudio: Bool) throws {
        guard isStreaming else { throw MediaError.notStreaming }
        guard !isRecordingVideo else { throw MediaError.alreadyRecording }
        guard hasFreeSpace() else { throw MediaError.noSpace }
        let slot = store.reserveFile(kind: .video)
        try videoRecorder.arm(url: slot.url, withAudio: withAudio)
        pendingVideo = slot
        isRecordingVideo = true
        recordingStartDate = .now
        DebugConsole.post("media: grabación de vídeo iniciada (audio: \(withAudio ? "sí" : "no"))", "media")
    }

    func stopVideoRecording() async {
        guard isRecordingVideo, let slot = pendingVideo else { return }
        isRecordingVideo = false
        recordingStartDate = nil
        pendingVideo = nil
        do {
            let r = try await videoRecorder.finish()
            try store.addFile(id: slot.id, kind: .video, url: r.url, duration: r.duration,
                              width: r.width, height: r.height, hasAudio: r.hasAudio)
            DebugConsole.post("media: vídeo guardado · \(String(format: "%.1f", r.duration)) s · \(r.width)×\(r.height)", "media")
            onMessage("Vídeo guardado en la biblioteca")
        } catch {
            try? FileManager.default.removeItem(at: slot.url)
            onError(error.localizedDescription)
        }
    }

    // MARK: - Audio independiente

    func startAudioRecording(blockedReason: String?) async {
        if let blockedReason { onError(blockedReason); return }
        guard !isRecordingVideo else { onError("Detén la grabación de vídeo antes de grabar audio."); return }
        guard hasFreeSpace() else { onError(MediaError.noSpace.localizedDescription); return }
        let slot = store.reserveFile(kind: .audio)
        do {
            try await audio.start(to: slot.url)
            pendingAudio = slot
            DebugConsole.post("media: grabación de audio iniciada (\(audio.inputName ?? "?"))", "media")
        } catch {
            try? FileManager.default.removeItem(at: slot.url)
            onError(error.localizedDescription)
        }
    }

    func stopAudioRecording() {
        guard let finished = audio.stop() else {
            if let slot = pendingAudio { try? FileManager.default.removeItem(at: slot.url) }
            pendingAudio = nil
            onError("No se pudo guardar el audio.")
            return
        }
        saveAudio(finished)
        pendingAudio = nil
    }

    private func saveAudio(_ finished: AudioRecorderService.Finished) {
        guard let slot = pendingAudio else { return }
        do {
            try store.addFile(id: slot.id, kind: .audio, url: finished.url, duration: finished.duration)
            DebugConsole.post("media: audio guardado · \(String(format: "%.1f", finished.duration)) s", "media")
            onMessage("Audio guardado en la biblioteca")
        } catch {
            onError(error.localizedDescription)
        }
    }
}
