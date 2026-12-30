import SwiftUI

/// Visor inmersivo a pantalla completa sobre el Control Center.
///
/// Tres acciones distintas:
/// - **Minimizar** (⌄): vuelve al Control Center; el streaming sigue.
/// - **Cerrar** (✕): cierra el visor y detiene el streaming; la sesión con las gafas se mantiene.
/// - **Detener vídeo** (■ en los controles): para el streaming pero se queda en el visor.
struct ImmersiveViewer: View {
    let vm: CameraViewModel
    let onMinimize: () -> Void
    let onClose: () -> Void

    @State private var flash = false

    var body: some View {
        ZStack {
            MaraPalette.midnight.ignoresSafeArea()
            video
            Color.white.opacity(flash ? 0.8 : 0).ignoresSafeArea().allowsHitTesting(false)
        }
        .overlay(alignment: .top) { topBar }
        .overlay(alignment: .bottom) { bottomBar }
        .overlay(alignment: .top) { errorBanner }
        .preferredColorScheme(.dark)
        .tint(MaraColor.accent)
        .statusBarHidden()
        .animation(.smooth, value: vm.currentVideoFrame == nil)
        .animation(.smooth, value: vm.isStreaming)
        .animation(.smooth, value: vm.speech.isListening)
        .animation(.smooth, value: vm.showError)
        .sensoryFeedback(.success, trigger: vm.photoCount)
        .sensoryFeedback(.impact(weight: .light), trigger: vm.isStreaming)
        .sensoryFeedback(.impact(weight: .medium), trigger: vm.speech.isListening)
        .sensoryFeedback(.selection, trigger: vm.hasStream)
        // Arranca el vídeo una sola vez al abrir; no reinicia si ya hay stream o está en transición.
        .task {
            if vm.isSessionStarted, !vm.hasStream, !vm.isStreamTransitioning { await vm.startStreaming() }
        }
        // Si la sesión termina (gafas desconectadas, sesión cerrada), el visor no tiene sentido.
        .onChange(of: vm.hasSession) { _, active in if !active { onMinimize() } }
        .onChange(of: vm.photoCount) {
            flash = true
            Task {
                try? await Task.sleep(for: .milliseconds(60))
                withAnimation(.easeOut(duration: 0.35)) { flash = false }
            }
        }
        // Los diálogos de permiso del Control Center quedan tapados por este visor: se repiten aquí.
        .confirmationDialog(
            "Se abrirá Meta AI para conceder el permiso de cámara.",
            isPresented: Binding(get: { vm.showPermissionRedirectConfirm }, set: { vm.showPermissionRedirectConfirm = $0 }),
            titleVisibility: .visible
        ) {
            Button("Continuar") { Task { await vm.confirmCameraPermissionRedirect() } }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog(
            "Se abrirá Meta AI para conceder el permiso de micrófono.",
            isPresented: Binding(get: { vm.showMicPermissionConfirm }, set: { vm.showMicPermissionConfirm = $0 }),
            titleVisibility: .visible
        ) {
            Button("Continuar") { Task { await vm.confirmMicPermission() } }
            Button("Cancelar", role: .cancel) {}
        }
    }

    // MARK: - Vídeo

    @ViewBuilder
    private var video: some View {
        if let frame = vm.currentVideoFrame {
            Image(uiImage: frame).resizable().scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
                .accessibilityLabel("Vídeo en directo de las gafas")
        } else if vm.hasStream {
            StateView(kind: .loading, title: "Iniciando vídeo…",
                      message: "Esperando a las gafas (\(vm.streamStateText)).", systemImage: "video")
        } else {
            StateView(kind: .idle, title: "Vídeo detenido",
                      message: "La sesión sigue activa. Puedes reanudar el vídeo o hacer una foto.",
                      systemImage: "video.slash", actionTitle: "Reanudar vídeo") {
                DebugConsole.tap("visor: reanudar vídeo")
                Task { await vm.startStreaming() }
            }
            .disabled(!vm.isSessionStarted || vm.isStreamTransitioning)
        }
    }

    // MARK: - HUD y acciones de cierre

    private var topBar: some View {
        HStack(alignment: .top) {
            Button(action: { DebugConsole.tap("visor: minimizar"); onMinimize() }) { Image(systemName: "chevron.down") }
                .buttonStyle(MaraCircleButtonStyle())
                .accessibilityLabel("Minimizar visor")
                .accessibilityHint("Vuelve al Control Center y mantiene el vídeo")
            Spacer(minLength: MaraSpace.s)
            hud
            Spacer(minLength: MaraSpace.s)
            Button(action: { DebugConsole.tap("visor: cerrar y detener vídeo"); onClose() }) { Image(systemName: "xmark") }
                .buttonStyle(MaraCircleButtonStyle())
                .accessibilityLabel("Cerrar visor")
                .accessibilityHint("Detiene el vídeo y vuelve al Control Center")
        }
        .padding(.horizontal, MaraSpace.l)
        .padding(.top, MaraSpace.xs)
    }

    /// HUD discreto: FPS y resolución, duración y capturas.
    private var hud: some View {
        VStack(spacing: MaraSpace.xs) {
            if let start = vm.media.recordingStartDate { RecordingPill(start: start) }
            if vm.isStreaming {
                StatusPill(text: "\(vm.fps) fps · \(vm.currentVideoFrame?.pixelSizeText ?? "—")",
                           systemImage: "dot.radiowaves.left.and.right")
                    .monospacedDigit()
                if let start = vm.streamStartDate {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let t = max(0, Int(context.date.timeIntervalSince(start)))
                        StatusPill(text: String(format: "%02d:%02d", t / 60, t % 60), systemImage: "timer").monospacedDigit()
                    }
                }
            } else if vm.hasStream, vm.currentVideoFrame != nil {
                StatusPill(text: "En pausa", systemImage: "pause.fill", tint: MaraColor.warning)
            }
            if vm.isCapturingPhoto {
                StatusPill(text: "Capturando…" + (vm.photoProgress.map { " \(Int($0 * 100)) %" } ?? ""), systemImage: "camera").monospacedDigit()
            }
        }
        .transition(.opacity)
    }

    @ViewBuilder
    private var errorBanner: some View {
        if vm.showError {
            ErrorBanner(message: vm.errorMessage) { vm.dismissError() }
                .padding(.horizontal, MaraSpace.l)
                .padding(.top, 64)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    // MARK: - Controles

    private var bottomBar: some View {
        VStack(spacing: MaraSpace.s) {
            LiveCaption(speech: vm.speech)
                .padding(.horizontal, MaraSpace.l)
            HStack(spacing: MaraSpace.xl) {
                Button {
                    DebugConsole.tap(vm.hasStream ? "visor: detener vídeo" : "visor: iniciar vídeo")
                    if vm.hasStream { vm.stopStreaming() } else { Task { await vm.startStreaming() } }
                } label: {
                    Image(systemName: vm.hasStream ? "stop.fill" : "video.fill").contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(MaraCircleButtonStyle(isActive: vm.hasStream))
                .disabled(!vm.isSessionStarted || vm.isStreamTransitioning || vm.media.isAudioBusy)
                .accessibilityLabel(vm.hasStream ? "Detener vídeo" : "Iniciar vídeo")

                Button { DebugConsole.tap(vm.isRecording ? "visor: detener grabación" : "visor: grabar vídeo"); vm.toggleRecording() } label: {
                    Image(systemName: vm.isRecording ? "stop.circle.fill" : "record.circle").contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(RecordButtonStyle(isRecording: vm.isRecording))
                .disabled(!vm.isStreaming && !vm.isRecording)
                .accessibilityLabel(vm.isRecording ? "Detener grabación" : "Grabar vídeo")

                Button { DebugConsole.tap("visor: hacer foto"); vm.takePhoto() } label: { Color.clear.frame(width: 60, height: 60) }
                    .buttonStyle(ShutterButtonStyle())
                    .disabled(!vm.isSessionStarted || vm.isCapturingPhoto)
                    .accessibilityLabel("Hacer foto")

                Button { DebugConsole.tap(vm.speech.isListening ? "visor: detener voz" : "visor: iniciar voz"); Task { await vm.toggleSpeech() } } label: {
                    Image(systemName: vm.speech.isListening ? "waveform" : "mic.fill").contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(MaraCircleButtonStyle(isActive: vm.speech.isListening))
                .disabled(!vm.isSessionStarted && !vm.speech.isListening)
                .accessibilityLabel(vm.speech.isListening ? "Detener escucha" : "Iniciar escucha")
            }
            .padding(.horizontal, MaraSpace.xl).padding(.vertical, MaraSpace.s)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(MaraColor.stroke, lineWidth: 1))
        }
        .padding(.bottom, MaraSpace.s)
    }
}

/// Botón circular de grabación: rojo mientras graba.
private struct RecordButtonStyle: ButtonStyle {
    var isRecording: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(isRecording ? Color.white : MaraColor.danger)
            .frame(width: 44, height: 44)
            .background { Circle().fill(isRecording ? AnyShapeStyle(MaraColor.danger) : AnyShapeStyle(.regularMaterial)) }
            .overlay(Circle().stroke(MaraColor.stroke, lineWidth: 1))
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.smooth(duration: 0.2), value: configuration.isPressed)
    }
}
