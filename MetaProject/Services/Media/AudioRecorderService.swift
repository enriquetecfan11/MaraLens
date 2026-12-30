import AVFoundation
import Foundation

/// Grabación de audio independiente con el micrófono de las gafas (Bluetooth manos libres, HFP).
/// No usa el micrófono del iPhone: si las gafas no están en la ruta de entrada, falla con un error claro.
@Observable
@MainActor
final class AudioRecorderService {
    enum State { case idle, preparing, recording }

    struct Finished {
        let url: URL
        let duration: Double
    }

    private(set) var state: State = .idle
    private(set) var startDate: Date?
    private(set) var inputName: String?
    private(set) var lastError: String?
    /// Se llama cuando la grabación termina sola (interrupción, desconexión) con lo grabado hasta ese momento.
    @ObservationIgnored var onInterrupted: ((Finished?, String) -> Void)?

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var writer: AudioFileWriter?
    @ObservationIgnored private var url: URL?
    @ObservationIgnored private var observers: [Task<Void, Never>] = []

    var isBusy: Bool { state != .idle }

    // MARK: - Inicio

    func start(to url: URL) async throws {
        guard state == .idle else { throw MediaError.alreadyRecording }
        state = .preparing
        lastError = nil
        do {
            guard await AVAudioApplication.requestRecordPermission() else { throw MediaError.microphonePermissionDenied }
            _ = try await AudioSessionControl.activateGlassesMicrophone()
            let session = AVAudioSession.sharedInstance()

            let engine = AVAudioEngine()
            let format = engine.inputNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw MediaError.glassesMicrophoneUnavailable }
            let writer = try AudioFileWriter(url: url, format: format)
            Self.installTap(on: engine.inputNode, format: format, writer: writer)
            engine.prepare()
            try engine.start()

            // La ruta HFP tarda en estabilizarse: se comprueba antes de dar la grabación por buena.
            try await Task.sleep(for: .milliseconds(800))
            guard session.currentRoute.inputs.contains(where: { $0.portType == .bluetoothHFP }) else {
                engine.inputNode.removeTap(onBus: 0); engine.stop(); writer.close()
                try? FileManager.default.removeItem(at: url)
                await AudioSessionControl.deactivate()
                throw MediaError.glassesMicrophoneUnavailable
            }
            self.engine = engine; self.writer = writer; self.url = url
            inputName = session.currentRoute.inputs.first?.portName
            startDate = .now
            state = .recording
            observe(engine: engine)
        } catch {
            state = .idle
            lastError = error.localizedDescription
            await AudioSessionControl.deactivate()
            throw error
        }
    }

    /// El tap se crea fuera del actor: se ejecuta en el hilo de audio.
    nonisolated private static func installTap(on node: AVAudioInputNode, format: AVAudioFormat, writer: AudioFileWriter) {
        node.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in writer.write(buffer) }
    }

    // MARK: - Parada

    @discardableResult
    func stop() -> Finished? {
        guard state == .recording, let engine, let writer, let url else { state = .idle; return nil }
        let duration = startDate.map { Date.now.timeIntervalSince($0) } ?? writer.seconds
        teardown(engine: engine, writer: writer)
        return writer.failure == nil ? Finished(url: url, duration: max(duration, writer.seconds)) : nil
    }

    private func teardown(engine: AVAudioEngine, writer: AudioFileWriter) {
        observers.forEach { $0.cancel() }
        observers = []
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        writer.close()
        self.engine = nil; self.writer = nil
        startDate = nil; inputName = nil
        state = .idle
        Task { await AudioSessionControl.deactivate() }
    }

    // MARK: - Interrupciones

    private func observe(engine: AVAudioEngine) {
        let center = NotificationCenter.default
        observers.append(Task { [weak self] in
            for await note in center.notifications(named: AVAudioSession.interruptionNotification) {
                let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                    .flatMap(AVAudioSession.InterruptionType.init(rawValue:)) == .began
                if began { self?.interrupt("La grabación se interrumpió (llamada u otra app).") }
            }
        })
        observers.append(Task { [weak self] in
            for await note in center.notifications(named: AVAudioSession.routeChangeNotification) {
                let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                    .flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
                let stillHFP = AVAudioSession.sharedInstance().currentRoute.inputs.contains { $0.portType == .bluetoothHFP }
                if reason == .oldDeviceUnavailable || !stillHFP {
                    self?.interrupt("Se perdió la conexión con el micrófono de las gafas.")
                }
            }
        })
        observers.append(Task { [weak self] in
            for await _ in center.notifications(named: .AVAudioEngineConfigurationChange, object: engine) {
                self?.interrupt("Cambió la configuración de audio y la grabación se detuvo.")
            }
        })
    }

    private func interrupt(_ message: String) {
        guard state == .recording else { return }
        lastError = message
        let finished = stop()
        onInterrupted?(finished, message)
    }
}

/// Escribe los búferes del micrófono en un .m4a (AAC). Se usa desde el hilo de audio.
nonisolated final class AudioFileWriter: @unchecked Sendable {
    private let lock = NSLock()
    private var file: AVAudioFile?
    private var frames: AVAudioFramePosition = 0
    private let sampleRate: Double
    private(set) var failure: String?

    init(url: URL, format: AVAudioFormat) throws {
        sampleRate = format.sampleRate
        file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 48_000,
        ], commonFormat: format.commonFormat, interleaved: format.isInterleaved)
    }

    var seconds: Double { lock.withLock { Double(frames) / sampleRate } }

    func write(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            guard let file, failure == nil else { return }
            do { try file.write(from: buffer); frames += AVAudioFramePosition(buffer.frameLength) }
            catch { failure = error.localizedDescription }
        }
    }

    func close() { lock.withLock { file = nil } }
}
