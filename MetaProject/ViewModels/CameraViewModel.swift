import Foundation
import MWDATCamera
import MWDATCore
import MWDATInputs
import Observation
import UIKit


/// Gravedad de un evento de la consola.
enum LogLevel { case info, warning, error }

/// Una línea de la consola de eventos de la interfaz.
struct LogLine: Identifiable {
    let id = UUID()
    let time: String
    let text: String
    let level: LogLevel
}

/// Gestiona la sesión con las gafas, el vídeo en directo, las fotos y la telemetría que muestra el HUD.
@Observable
@MainActor
final class CameraViewModel {
    /// Hay unas gafas elegibles activas (puestas y conectadas).
    private(set) var hasActiveDevice = false
    /// Estado de la sesión, reflejado desde el SDK.
    private(set) var sessionState: DeviceSessionState = .idle
    /// Resultado del último chequeo/petición del permiso de cámara.
    private(set) var cameraPermissionGranted = false
    /// Pide confirmación antes de saltar a Meta AI para dar el permiso.
    var showPermissionRedirectConfirm = false

    /// Foto recién capturada, pendiente de guardar o descartar (se muestra en una hoja).
    var capturedPhoto: UIImage?
    private(set) var isCapturingPhoto = false
    /// Progreso (0…1) de la transferencia de la foto desde las gafas, si el SDK lo informa.
    private(set) var photoProgress: Double?
    /// Contador de fotos recibidas (sirve para disparar el feedback háptico en la vista).
    private(set) var photoCount = 0
    /// Mensaje breve tras guardar la foto.
    var saveMessage: String?
    /// Fotos de esta sesión, la más reciente primero (se pierden al cerrar la app si no se guardan).
    private(set) var photos: [UIImage] = []

    /// Telemetría de movimiento y transcripción de voz (capacidades experimentales).
    let motion = MotionMonitor()
    let speech = SpeechMonitor()
    /// Pide confirmación antes de saltar a Meta AI para dar el permiso de micrófono.
    var showMicPermissionConfirm = false

    /// Consola de eventos y telemetría para el HUD.
    private(set) var eventLog: [LogLine] = []
    private(set) var fps = 0
    private(set) var sessionStartDate: Date?
    /// Inicio del streaming actual (para la duración que muestra el HUD). Nil si no hay streaming.
    private(set) var streamStartDate: Date?

    /// Último fotograma decodificado, listo para mostrar.
    private(set) var currentVideoFrame: UIImage?
    /// Estado del stream, reflejado desde el SDK.
    private(set) var streamState: StreamState = .stopped
    var isStreaming: Bool { streamState == .streaming }
    var hasStream: Bool { streamState != .stopped }
    /// El stream está arrancando o parándose: conviene bloquear el botón de vídeo.
    var isStreamTransitioning: Bool { streamState == .starting || streamState == .stopping }
    var streamStateText: String {
        switch streamState {
        case .streaming: return "en directo"
        case .starting: return "iniciando"
        case .waitingForDevice: return "esperando a las gafas"
        case .stopping: return "parando"
        case .stopped: return "parado"
        case .paused: return "en pausa"
        }
    }
    var showError = false
    var errorMessage = ""

    var hasSession: Bool {
        switch sessionState {
        case .starting, .started, .paused, .stopping: return true
        case .idle, .stopped: return false
        }
    }
    var isSessionStarted: Bool { sessionState == .started }

    @ObservationIgnored private let wearables: WearablesInterface
    @ObservationIgnored private var frameCounter = 0
    @ObservationIgnored private var fpsTask: Task<Void, Never>?
    @ObservationIgnored private let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()
    @ObservationIgnored private let deviceSelector: AutoDeviceSelector
    @ObservationIgnored private var deviceSession: DeviceSession?
    @ObservationIgnored private var deviceMonitorTask: Task<Void, Never>?
    @ObservationIgnored private let sessionTokenBag = ListenerTokenBag()
    @ObservationIgnored private var inputs: Inputs?
    @ObservationIgnored private var inputTask: Task<Void, Never>?
    @ObservationIgnored private let inputTokenBag = ListenerTokenBag()
    // Foto independiente (sin vídeo): su propia cámara y listeners.
    @ObservationIgnored private var photoCamera: MWDATCamera.Camera?
    @ObservationIgnored private var standalonePhoto: Photo?
    @ObservationIgnored private let photoTokenBag = ListenerTokenBag()
    @ObservationIgnored private var photoTimeoutTask: Task<Void, Never>?
    @ObservationIgnored private var photoRequestedAt: Date?
    @ObservationIgnored private var lastDragLog = Date.distantPast
    @ObservationIgnored private var camera: MWDATCamera.Camera?
    @ObservationIgnored private let streamTokenBag = ListenerTokenBag()
    // Los frames llegan comprimidos (HEVC); este decodificador los convierte en UIImage.
    @ObservationIgnored private let videoFrameDecoder = VideoFrameDecoder()
    /// Grabador de los frames HEVC (hilo del SDK) y Media Center (almacenamiento, audio, reproducción).
    @ObservationIgnored private let videoRecorder: VideoRecorder
    let media: MediaCenter

    init(wearables: WearablesInterface) {
        self.wearables = wearables
        let recorder = VideoRecorder()
        self.videoRecorder = recorder
        self.media = MediaCenter(videoRecorder: recorder)
        // El selector automático elige las gafas disponibles por nosotros.
        self.deviceSelector = AutoDeviceSelector(wearables: wearables)
        media.onMessage = { [weak self] in self?.saveMessage = $0 }
        media.onError = { [weak self] in self?.showError($0) }
        motion.onEvent = { [weak self] in self?.note($0) }
        speech.onEvent = { [weak self] in self?.note($0) }
        deviceMonitorTask = Task { [weak self, deviceSelector] in
            for await deviceId in deviceSelector.activeDeviceStream() {
                guard let self else { return }
                let active = deviceId != nil
                if active != self.hasActiveDevice { self.note(active ? "gafas: activas" : "gafas: no disponibles") }
                self.hasActiveDevice = active
            }
        }
    }

    isolated deinit {
        deviceMonitorTask?.cancel()
        deviceSession?.stop()
    }

    // MARK: - Sesión

    /// Crea y arranca una DeviceSession. Una sesión puede estar conectada sin stream.
    func startSession() {
        guard !hasSession else { return }
        do throws(DeviceSessionError) {
            let session = try wearables.createSession(deviceSelector: deviceSelector)
            deviceSession = session
            // Nos suscribimos ANTES de start() para no perder transiciones iniciales.
            observe(session)
            sessionState = .starting
            try session.start()
        } catch {
            showError(error.localizedDescription)
            sessionState = .idle
            cleanupSession()
        }
    }

    /// stop() es terminal: cuando llega `.stopped` limpiamos y la próxima sesión será nueva.
    func endSession() {
        guard let session = deviceSession else { return }
        motion.stop(session: session)
        speech.stop(session: session)
        sessionState = .stopping
        session.stop()
    }

    private func observe(_ session: DeviceSession) {
        let id = ObjectIdentifier(session)
        session.statePublisher.listen { [weak self] state in
            Task { @MainActor [weak self] in self?.handleStateChange(state, sessionID: id) }
        }.store(in: sessionTokenBag)
        session.errorPublisher.listen { [weak self] error in
            Task { @MainActor [weak self] in self?.showError(error.localizedDescription) }
        }.store(in: sessionTokenBag)
    }

    private func handleStateChange(_ state: DeviceSessionState, sessionID: ObjectIdentifier) {
        // Ignora eventos de una sesión antigua.
        guard let deviceSession, ObjectIdentifier(deviceSession) == sessionID else { return }
        sessionState = state
        note("sesión: \(state.description)")
        if state == .started {
            if sessionStartDate == nil { sessionStartDate = Date() }
            attachInputs()
        }
        if state == .stopped {
            stopRecording()
            sessionStartDate = nil
            motion.stop(session: deviceSession)
            speech.stop(session: deviceSession)
            teardownStandalonePhoto()
            detachInputs()
            cleanupSession()
        }
    }

    private func cleanupSession() {
        sessionTokenBag.clear()
        deviceSession = nil
    }

    // MARK: - Stream de vídeo

    /// Arranca el vídeo. Requiere una sesión iniciada. Primero consulta el permiso de cámara
    /// (sin redirigir); si falta, pide confirmar el salto a Meta AI.
    func startStreaming() async {
        guard let session = deviceSession, session.state == .started else {
            showError("Inicia primero la sesión.")
            return
        }
        guard camera == nil else { return }
        do {
            if try await wearables.checkPermissionStatus(.camera) == .granted {
                beginStream(on: session)
            } else {
                showPermissionRedirectConfirm = true
            }
        } catch {
            showError(error.localizedDescription)
        }
    }

    /// Confirmado por el usuario: abre Meta AI para el permiso y, si se concede, arranca el vídeo.
    func confirmCameraPermissionRedirect() async {
        showPermissionRedirectConfirm = false
        guard let session = deviceSession, session.state == .started, camera == nil else { return }
        do {
            guard try await wearables.requestPermission(.camera) == .granted else {
                showError("Permiso de cámara denegado")
                return
            }
        } catch {
            showError(error.localizedDescription)
            return
        }
        beginStream(on: session)
    }

    private func beginStream(on session: DeviceSession) {
        guard camera == nil else { return }
        // Siempre hvc1 (HEVC comprimido): permite grabar sin recodificar. Resolución, FPS y audio salen de los ajustes.
        let config = media.settings.streamConfiguration()
        do {
            guard let newCamera = try session.addCamera(config: config) else {
                showError("No se pudo crear la cámara. Inténtalo de nuevo.")
                return
            }
            camera = newCamera
            // Nos suscribimos ANTES de start() para no perder transiciones iniciales.
            observe(stream: newCamera.stream)
            streamState = .starting
            startFPSMonitor()
            newCamera.stream.start()
        } catch {
            camera = nil
            showError(error.localizedDescription)
        }
    }

    // MARK: - Grabación de vídeo

    var isRecording: Bool { media.isRecordingVideo }

    /// Graba el stream actual en la biblioteca. Requiere vídeo en directo; el audio solo si el stream lo trae.
    func startRecording() {
        do {
            try media.startVideoRecording(isStreaming: isStreaming,
                                          withAudio: camera?.stream.streamConfiguration.audioCodec != nil)
            note("grabación de vídeo: iniciada")
        } catch {
            showError(error.localizedDescription)
        }
    }

    func stopRecording() {
        guard media.isRecordingVideo else { return }
        note("grabación de vídeo: detenida")
        Task { await media.stopVideoRecording() }
    }

    func toggleRecording() { if isRecording { stopRecording() } else { startRecording() } }

    /// Para el vídeo pero mantiene la sesión conectada.
    func stopStreaming() {
        guard let activeCamera = camera else { return }
        stopRecording()
        streamState = .stopping
        activeCamera.stop()
    }

    private func observe(stream: MWDATCamera.Stream) {
        stream.statePublisher.listen { [weak self] state in
            Task { @MainActor [weak self] in self?.handleStreamStateChange(state) }
        }.store(in: streamTokenBag)

        stream.videoFramePublisher.listen { [weak self] frame in
            guard let self else { return }
            // Decodificamos fuera del hilo principal y solo publicamos la imagen en él.
            self.videoRecorder.append(video: frame.sampleBuffer)
            let image = self.videoFrameDecoder.decode(frame.sampleBuffer)
            Task { @MainActor [weak self] in
                if let image {
                    self?.currentVideoFrame = image
                    self?.frameCounter += 1
                }
            }
        }.store(in: streamTokenBag)

        // Audio del stream (solo si la configuración lo pidió): se entrega al grabador con su marca de tiempo.
        if media.settings.recordAudioWithVideo {
            stream.audioFramePublisher.listen { [weak self] frame in
                self?.videoRecorder.append(audio: frame.pcmBuffer, at: frame.presentationTimeStamp)
            }.store(in: streamTokenBag)
        }

        stream.errorPublisher.listen { [weak self] error in
            Task { @MainActor [weak self] in self?.showError(error.localizedDescription) }
        }.store(in: streamTokenBag)

        // La foto llega de forma asíncrona, aquí, tras llamar a capturePhoto.
        stream.photoDataPublisher.listen { [weak self] data in
            Task { @MainActor [weak self] in self?.handlePhotoData(data) }
        }.store(in: streamTokenBag)
    }

    // MARK: - Botón físico de las gafas (Inputs)

    /// Escucha los eventos del botón de captura. addInputs solo funciona con la sesión en `.started`.
    /// Solo reaccionamos a la pulsación corta (hacer foto); el resto se registra y se ignora.
    private func attachInputs() {
        guard inputs == nil, let session = deviceSession else { return }
        do {
            // consumeBack: false -> el gesto "atrás" lo sigue gestionando el sistema.
            guard let newInputs = try session.addInputs(configuration: InputsConfiguration(consumeBack: false)) else {
                DebugConsole.post("error: addInputs devolvió nil (la sesión no está en .started)", "inputs", level: .error)
                return
            }
            inputs = newInputs
            note("botón de captura: escuchando")
            newInputs.errorPublisher.listen { error in
                DebugConsole.post("error de Inputs: \(String(describing: error))", "inputs", level: .error)
            }.store(in: inputTokenBag)
            let events = newInputs.events
            inputTask = Task { [weak self] in
                for await event in events {
                    self?.handleInput(event)
                }
            }
        } catch {
            DebugConsole.post("error: no se pudo activar Inputs: \(String(describing: error))", "inputs", level: .error)
        }
    }

    /// Registra cada evento de las gafas (táctil, botón de acción, captura, atrás…). Los arrastres se limitan a uno cada 0,5 s.
    private func logInput(_ event: InputEvent) {
        switch event {
        case .nav(let direction, let source, _): DebugConsole.post("gafas · navegación \(direction) (\(source))", "inputs")
        case .select(let source, _): DebugConsole.post("gafas · seleccionar (\(source))", "inputs")
        case .back(let source, _): DebugConsole.post("gafas · atrás (\(source))", "inputs")
        case .button(let type, let source, _): DebugConsole.post("gafas · botón \(type) (\(source))", "inputs")
        case .capture(let press, let source, _): DebugConsole.post("gafas · botón de captura \(press) (\(source))", "inputs")
        case .drag(let action, _, _, _, _, let source, _):
            let now = Date()
            guard now.timeIntervalSince(lastDragLog) > 0.5 else { return }
            lastDragLog = now
            DebugConsole.post("gafas · arrastre \(action) (\(source))", "inputs")
        @unknown default: DebugConsole.post("gafas · evento desconocido \(event)", "inputs")
        }
    }

    private func detachInputs() {
        inputTask?.cancel()
        inputTask = nil
        inputTokenBag.clear()
        if inputs != nil { try? deviceSession?.removeInputs() }
        inputs = nil
    }

    private func handleInput(_ event: InputEvent) {
        logInput(event)
        if case .capture(let pressType, _, _) = event {
            // Solo la pulsación corta hace foto. Con vídeo, desde el stream; sin vídeo, independiente.
            // Pulsación corta: foto. Pulsación larga: inicia o detiene la grabación de vídeo.
            if pressType == .shortPress { takePhoto() }
            if pressType == .hold { toggleRecording() }
        }
    }

    // MARK: - Foto

    /// Punto único para hacer una foto: desde el stream si hay vídeo, o de forma independiente si no.
    func takePhoto() {
        if camera != nil { capturePhoto() }
        else if media.settings.photoMode == .viaStream { captureViaTemporaryStream() }
        else { captureStandalonePhoto() }
    }

    /// Foto sin vídeo puesto: abre el stream un momento, espera el primer fotograma, hace la foto con él
    /// y lo cierra si lo abrió ella. Evita la cámara de foto independiente, que puede agotar el tiempo.
    func captureViaTemporaryStream() {
        guard !isCapturingPhoto else { note("foto: ya hay una captura en curso"); return }
        guard let session = deviceSession, session.state == .started else {
            showError("Inicia primero la sesión.")
            return
        }
        isCapturingPhoto = true
        photoRequestedAt = .now
        note("foto: solicitada sin vídeo (vía stream temporal)")
        Task { @MainActor [self] in
            let openedByUs = camera == nil
            if openedByUs { await startStreaming() }
            guard camera != nil else {
                isCapturingPhoto = false
                note("foto: no se pudo abrir el stream temporal")
                return
            }
            let deadline = Date.now.addingTimeInterval(10)
            while !(isStreaming && currentVideoFrame != nil), Date.now < deadline, camera != nil {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard isStreaming, currentVideoFrame != nil else {
                isCapturingPhoto = false
                if openedByUs { stopStreaming() }
                note("foto: el stream temporal no llegó a emitir")
                showError("No llegó vídeo de las gafas para hacer la foto.")
                return
            }
            try? await Task.sleep(for: .milliseconds(350))  // un instante para que la imagen se estabilice
            requestStreamPhoto()
            while isCapturingPhoto, camera != nil { try? await Task.sleep(for: .milliseconds(100)) }
            if openedByUs { stopStreaming() }
        }
    }

    /// Pide una foto a las gafas. Requiere vídeo en directo. El resultado llega por photoDataPublisher.
    func capturePhoto() {
        guard !isCapturingPhoto else { note("foto: ya hay una captura en curso"); return }
        guard isStreaming else {
            note("foto: el vídeo aún no está en directo (\(streamStateText))")
            showError("Espera a que el vídeo esté en directo para hacer la foto.")
            return
        }
        requestStreamPhoto()
    }

    /// Pide la foto al stream activo; si no llega en 6 s se guarda el fotograma actual.
    private func requestStreamPhoto() {
        isCapturingPhoto = true
        note("foto: solicitada desde el stream (\(media.settings.livePhotoFormat.title))")
        photoRequestedAt = .now
        armPhotoTimeout(after: 6, frameFallback: true)
        let started = camera?.stream.capturePhoto(format: media.settings.livePhotoFormat.sdk) ?? false
        if !started {
            photoTimeoutTask?.cancel()
            isCapturingPhoto = false
            showError("No se pudo hacer la foto. Puede que no haya espacio o que haya otra captura en curso.")
        }
    }

    /// Foto sin vídeo en directo: abre la cámara solo para esta captura y la cierra al terminar.
    func captureStandalonePhoto() {
        guard !isCapturingPhoto, photoCamera == nil else { note("foto: ya hay una captura en curso"); return }
        guard let session = deviceSession, session.state == .started else {
            showError("Inicia primero la sesión.")
            return
        }
        isCapturingPhoto = true
        note("foto: solicitada sin vídeo (\(media.settings.photoResolution.title), \(media.settings.photoQuality.title))")
        photoRequestedAt = .now
        armPhotoTimeout(after: 20)
        Task { @MainActor [self] in
            do {
                guard try await wearables.checkPermissionStatus(.camera) == .granted else {
                    isCapturingPhoto = false
                    showError("Falta el permiso de cámara. Pulsa «Iniciar vídeo» una vez para concedérselo.")
                    return
                }
                // Config por defecto: aquí no hay stream, solo usamos camera.photo.
                guard let newCamera = try session.addCamera(config: StreamConfiguration()) else {
                    isCapturingPhoto = false
                    showError("No se pudo crear la cámara para la foto.")
                    return
                }
                photoCamera = newCamera
                let photo = newCamera.photo
                standalonePhoto = photo

                // Listeners ANTES de start().
                photo.statePublisher.listen { [weak self] state in
                    Task { @MainActor [weak self] in self?.handlePhotoState(state) }
                }.store(in: photoTokenBag)
                photo.photoDataPublisher.listen { [weak self] capture in
                    Task { @MainActor [weak self] in self?.handleStandalonePhoto(capture) }
                }.store(in: photoTokenBag)
                photo.transferProgressPublisher.listen { [weak self] progress in
                    Task { @MainActor [weak self] in self?.handlePhotoProgress(progress) }
                }.store(in: photoTokenBag)
                photo.errorPublisher.listen { [weak self] error in
                    Task { @MainActor [weak self] in self?.handlePhotoError(error) }
                }.store(in: photoTokenBag)

                photo.start()
            } catch {
                showError(error.localizedDescription)
                teardownStandalonePhoto()
            }
        }
    }

    private func handlePhotoError(_ error: PhotoError) {
        photoTimeoutTask?.cancel()
        note("error: la captura directa falló (\(String(describing: error)))")
        teardownStandalonePhoto()
        // En lugar de dejar al usuario sin foto, se reintenta con el stream temporal.
        if hasSession, camera == nil {
            note("foto: se reintenta vía stream temporal")
            captureViaTemporaryStream()
        } else {
            showError("Error al hacer la foto: \(String(describing: error))")
        }
    }

    /// Si la foto no llega a tiempo se libera el botón. Con vídeo en directo, en lugar de fallar se guarda
    /// el fotograma que se está viendo (menor resolución, pero inmediato).
    private func armPhotoTimeout(after seconds: Double, frameFallback: Bool = false) {
        photoTimeoutTask?.cancel()
        photoTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, self.isCapturingPhoto else { return }
            self.note("foto: sin respuesta de las gafas en \(Int(seconds)) s")
            self.isCapturingPhoto = false
            if frameFallback, let frame = self.currentVideoFrame, let data = frame.jpegData(compressionQuality: 0.92) {
                self.note("foto: se guarda el fotograma del vídeo (\(frame.pixelSizeText))")
                self.media.savePhoto(data)
                self.registerPhoto(frame, bytes: data.count)
            } else if self.hasSession, self.camera == nil {
                self.teardownStandalonePhoto()
                self.note("foto: se reintenta vía stream temporal")
                self.captureViaTemporaryStream()
            } else {
                self.teardownStandalonePhoto()
                self.showError("La foto no llegó de las gafas. Inténtalo de nuevo.")
            }
        }
    }

    private func noteElapsedPhoto() {
        guard let t = photoRequestedAt else { return }
        note("foto: recibida en \(Int(Date.now.timeIntervalSince(t) * 1000)) ms")
        photoRequestedAt = nil
    }

    private func handlePhotoProgress(_ progress: PhotoTransferProgress) {
        let previous = photoProgress ?? 0
        photoProgress = progress.fraction
        if Int(progress.fraction * 10) != Int(previous * 10) {
            note("foto: transferencia \(Int(progress.fraction * 100)) % (\(progress.bytesReceived / 1024) de \(progress.totalBytes / 1024) KB)")
        }
        armPhotoTimeout(after: 20)  // mientras llegan datos no se da por perdida
    }

    private func handlePhotoState(_ state: PhotoState) {
        note("foto: estado \(state)")
        // Hay que esperar a .started antes de pedir la captura.
        if state == .started, isCapturingPhoto {
            standalonePhoto?.capturePhoto(resolution: media.settings.photoResolution.sdk, quality: media.settings.photoQuality.sdk)
        }
    }

    private func handleStandalonePhoto(_ capture: PhotoCaptureData) {
        photoTimeoutTask?.cancel()
        noteElapsedPhoto()
        if let image = UIImage(data: capture.imageData) {
            media.savePhoto(capture.imageData)
            registerPhoto(image, bytes: capture.imageData.count)
        } else {
            showError("La foto recibida no se pudo leer.")
        }
        teardownStandalonePhoto()
    }

    private func teardownStandalonePhoto() {
        photoProgress = nil
        photoTokenBag.clear()
        standalonePhoto?.stop()
        photoCamera?.stop()
        standalonePhoto = nil
        photoCamera = nil
        isCapturingPhoto = false
    }

    private func handlePhotoData(_ data: PhotoData) {
        photoTimeoutTask?.cancel()
        photoProgress = nil
        noteElapsedPhoto()
        isCapturingPhoto = false
        if let image = UIImage(data: data.data) {
            media.savePhoto(data.data)
            registerPhoto(image, bytes: data.data.count)
        } else {
            showError("La foto recibida no se pudo leer.")
        }
    }

    /// Añade la foto a la galería de la sesión (no abre ninguna hoja: se ve en la tira de miniaturas).
    private func registerPhoto(_ image: UIImage, bytes: Int) {
        photos.insert(image, at: 0)
        if photos.count > 20 { photos.removeLast() }
        photoCount += 1
        note("foto recibida: \(bytes / 1024) KB")
    }

    /// Abre una foto de la galería para verla o guardarla.
    func viewPhoto(_ image: UIImage) { capturedPhoto = image }

    /// Guarda la foto en el carrete (usa NSPhotoLibraryAddUsageDescription del Info.plist).
    func saveCapturedPhoto() {
        guard let image = capturedPhoto else { return }
        save(image)
        capturedPhoto = nil
    }

    /// Guarda en el carrete una foto concreta de la galería.
    func save(_ image: UIImage) {
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        saveMessage = "Foto guardada en el carrete"
        note("foto guardada en el carrete")
    }

    func discardCapturedPhoto() { capturedPhoto = nil }

    private func handleStreamStateChange(_ state: StreamState) {
        streamState = state
        note("vídeo: \(streamStateText)")
        if state == .streaming, streamStartDate == nil { streamStartDate = Date() }
        if state != .streaming && state != .paused { streamStartDate = nil }
        // Si el stream deja de emitir, se cierra y guarda la grabación en curso.
        if state != .streaming && state != .paused { stopRecording() }
        if state == .stopped { clearStreamResources() }
    }

    private func clearStreamResources() {
        streamTokenBag.clear()
        camera?.stop()
        camera = nil
        streamState = .stopped
        currentVideoFrame = nil
        isCapturingPhoto = false
        fpsTask?.cancel()
        fpsTask = nil
        fps = 0
        streamStartDate = nil
    }

    /// Mide los fotogramas por segundo realmente recibidos.
    private func startFPSMonitor() {
        fpsTask?.cancel()
        frameCounter = 0
        fpsTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                self.fps = self.frameCounter
                self.frameCounter = 0
            }
        }
    }

    // MARK: - Motion y voz

    func toggleMotion() {
        if motion.isRunning {
            motion.stop(session: deviceSession)
        } else if let session = deviceSession, session.state == .started {
            motion.start(session: session)
        } else {
            showError("Inicia primero la sesión.")
        }
    }

    /// Activa o desactiva la transcripción. Antes comprueba el permiso de micrófono (sin redirigir);
    /// si falta, pide confirmar el salto a Meta AI.
    func toggleSpeech() async {
        if speech.isListening {
            speech.stop(session: deviceSession)
            return
        }
        guard let session = deviceSession, session.state == .started else {
            showError("Inicia primero la sesión.")
            return
        }
        do {
            if try await wearables.checkPermissionStatus(.microphone) == .granted {
                speech.start(session: session)
            } else {
                showMicPermissionConfirm = true
            }
        } catch {
            showError(error.localizedDescription)
        }
    }

    func confirmMicPermission() async {
        showMicPermissionConfirm = false
        guard let session = deviceSession, session.state == .started else { return }
        do {
            guard try await wearables.requestPermission(.microphone) == .granted else {
                showError("Permiso de micrófono denegado")
                return
            }
            speech.start(session: session)
        } catch {
            showError(error.localizedDescription)
        }
    }

    // MARK: - Consola de eventos

    /// Clasifica un evento por su texto: error, advertencia o informativo.
    private static func level(for text: String) -> LogLevel {
        let t = text.lowercased()
        if t.contains("error") || t.contains("no se pudo") || t.contains("denegado") { return .error }
        if t.contains("no disponible") || t.contains("esperando") || t.contains("falta") || t.contains("pausa") { return .warning }
        return .info
    }

    /// Añade una línea con hora a la consola (máximo 50).
    func note(_ text: String) {
        eventLog.append(LogLine(time: timeFormatter.string(from: Date()), text: text, level: Self.level(for: text)))
        if eventLog.count > 50 { eventLog.removeFirst(eventLog.count - 50) }
        DebugConsole.post(text, "cam")
    }

    // MARK: - Errores

    func showError(_ message: String) {
        note("error: \(message)")
        errorMessage = message
        showError = true
    }

    func dismissError() { showError = false }
}
