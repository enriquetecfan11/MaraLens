import AVFoundation
import CoreMedia
import Foundation

/// Graba a un .mov los fotogramas HEVC del stream sin recodificar (passthrough).
/// Sin dependencias de Meta DAT ni de la interfaz: recibe `CMSampleBuffer` y, opcionalmente, PCM.
/// Seguro entre hilos: los fotogramas llegan por el hilo del SDK.
nonisolated final class VideoRecorder: @unchecked Sendable {
    struct Result {
        let url: URL
        let duration: Double
        let width: Int
        let height: Int
        let hasAudio: Bool
    }

    private let lock = NSLock()
    private var targetURL: URL?
    private var withAudio = false
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var startPTS: CMTime?
    private var lastPTS: CMTime = .zero
    private var size = (width: 0, height: 0)
    private var failure: String?
    /// Se avisa (desde el hilo del SDK) cuando el escritor falla a mitad de grabación.
    var onFailure: (@Sendable (String) -> Void)?

    var isArmed: Bool { lock.withLock { targetURL != nil } }

    /// Prepara la grabación. El archivo no se crea hasta el primer fotograma clave.
    func arm(url: URL, withAudio: Bool) throws {
        try lock.withLock {
            guard targetURL == nil else { throw MediaError.alreadyRecording }
            targetURL = url
            self.withAudio = withAudio
            writer = nil; videoInput = nil; audioInput = nil
            startPTS = nil; lastPTS = .zero; failure = nil
        }
    }

    // MARK: - Entrada de datos

    func append(video sampleBuffer: CMSampleBuffer) {
        var failed: String?
        lock.withLock {
            guard let url = targetURL, failure == nil else { return }
            if writer == nil {
                // Solo se puede empezar en un fotograma clave.
                guard sampleBuffer.isHEVCKeyframe(), let format = CMSampleBufferGetFormatDescription(sampleBuffer) else { return }
                do { try startWriter(url: url, format: format, pts: sampleBuffer.presentationTimeStamp) }
                catch { failure = error.localizedDescription; failed = failure; return }
            }
            guard let writer, let videoInput, writer.status == .writing else {
                if let writer, writer.status == .failed {
                    failure = writer.error?.localizedDescription ?? "fallo desconocido"; failed = failure
                }
                return
            }
            guard videoInput.isReadyForMoreMediaData else { return }  // se descarta el fotograma, no se bloquea el stream
            if videoInput.append(sampleBuffer) { lastPTS = sampleBuffer.presentationTimeStamp }
        }
        if let failed { onFailure?(failed) }
    }

    /// Audio PCM del stream, con la marca de tiempo alineada con el vídeo.
    func append(audio buffer: AVAudioPCMBuffer, at pts: CMTime) {
        guard let sample = Self.sampleBuffer(from: buffer, pts: pts) else { return }
        lock.withLock {
            guard let writer, writer.status == .writing, let audioInput, let startPTS,
                  CMTimeCompare(pts, startPTS) >= 0, audioInput.isReadyForMoreMediaData else { return }
            audioInput.append(sample)
        }
    }

    // MARK: - Cierre

    /// Cierra el archivo. Devuelve nil si nunca llegó un fotograma clave.
    func finish() async throws -> Result {
        let (writer, video, audio, url, start, last, size, hadAudio, failure) = lock.withLock {
            let snapshot = (self.writer, self.videoInput, self.audioInput, self.targetURL, self.startPTS,
                            self.lastPTS, self.size, self.audioInput != nil, self.failure)
            self.targetURL = nil; self.writer = nil; self.videoInput = nil; self.audioInput = nil
            return snapshot
        }
        guard let url else { throw MediaError.notStreaming }
        guard let writer, let start, writer.status == .writing || writer.status == .failed else {
            throw failure.map(MediaError.writerFailed) ?? MediaError.noFrames
        }
        if writer.status == .failed { throw MediaError.writerFailed(writer.error?.localizedDescription ?? "—") }
        video?.markAsFinished()
        audio?.markAsFinished()
        writer.endSession(atSourceTime: last)
        await writer.finishWriting()
        if writer.status != .completed {
            try? FileManager.default.removeItem(at: url)
            throw MediaError.writerFailed(writer.error?.localizedDescription ?? "no se pudo cerrar el archivo")
        }
        return Result(url: url, duration: max(0, (last - start).seconds), width: size.width, height: size.height,
                      hasAudio: hadAudio)
    }

    /// Descarta la grabación en curso y borra el archivo parcial.
    func cancel() {
        let (writer, url) = lock.withLock { () -> (AVAssetWriter?, URL?) in
            let r = (self.writer, self.targetURL)
            self.targetURL = nil; self.writer = nil; self.videoInput = nil; self.audioInput = nil
            return r
        }
        writer?.cancelWriting()
        if let url { try? FileManager.default.removeItem(at: url) }
    }

    // MARK: - Interno

    private func startWriter(url: URL, format: CMFormatDescription, pts: CMTime) throws {
        let w = try AVAssetWriter(outputURL: url, fileType: .mov)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: format)
        video.expectsMediaDataInRealTime = true
        guard w.canAdd(video) else { throw MediaError.writerFailed("formato de vídeo no admitido") }
        w.add(video)
        if withAudio {
            let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 16_000,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 48_000,
            ])
            audio.expectsMediaDataInRealTime = true
            if w.canAdd(audio) { w.add(audio); audioInput = audio }
        }
        guard w.startWriting() else { throw MediaError.writerFailed(w.error?.localizedDescription ?? "no se pudo abrir el archivo") }
        w.startSession(atSourceTime: pts)
        writer = w; videoInput = video; startPTS = pts; lastPTS = pts
        let dims = CMVideoFormatDescriptionGetDimensions(format)
        size = (Int(dims.width), Int(dims.height))
    }

    private static func sampleBuffer(from buffer: AVAudioPCMBuffer, pts: CMTime) -> CMSampleBuffer? {
        var asbd = buffer.format.streamDescription.pointee
        var format: CMAudioFormatDescription?
        guard CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                             magicCookie: nil, extensions: nil, formatDescriptionOut: &format) == noErr,
              let format else { return nil }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: Int32(asbd.mSampleRate)),
                                        presentationTimeStamp: pts, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil,
                                   refcon: nil, formatDescription: format, sampleCount: CMItemCount(buffer.frameLength),
                                   sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0,
                                   sampleSizeArray: nil, sampleBufferOut: &sample) == noErr, let sample else { return nil }
        guard CMSampleBufferSetDataBufferFromAudioBufferList(sample, blockBufferAllocator: kCFAllocatorDefault,
                                                             blockBufferMemoryAllocator: kCFAllocatorDefault, flags: 0,
                                                             bufferList: buffer.audioBufferList) == noErr else { return nil }
        return sample
    }
}
