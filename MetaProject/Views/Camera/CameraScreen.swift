import MWDATCore
import SwiftUI

extension UIImage: @retroactive Identifiable { public var id: ObjectIdentifier { ObjectIdentifier(self) } }

/// Inicio: Control Center. Módulos de dispositivo, estados, visor con controles y resumen de sesión.
/// Solo muestra datos que reporta el SDK; lo desconocido se indica como «—» o «No disponible».
struct CameraScreen: View {
    let vm: CameraViewModel
    let deviceMonitor: DeviceMonitor
    let wearablesViewModel: WearablesViewModel

    @State private var flash = false
    @State private var openedPhoto: UIImage?
    @State private var immersive = false
    @Namespace private var viewerNamespace

    private enum Phase: Equatable {
        case waitingGlasses, ready, startingSession, videoOff, startingVideo, live
    }

    private var phase: Phase {
        if vm.currentVideoFrame != nil { return .live }
        if vm.hasStream { return .startingVideo }
        if !vm.hasSession { return vm.hasActiveDevice ? .ready : .waitingGlasses }
        return vm.isSessionStarted ? .videoOff : .startingSession
    }

    /// El visor crece mientras hay vídeo (o se está arrancando).
    private var isExpanded: Bool { vm.hasStream || vm.currentVideoFrame != nil }
    private var device: DeviceMonitor.Entry? { deviceMonitor.primary }

    var body: some View {
        NavigationStack {
            // El contenido mide al menos lo que el área visible: el módulo del visor absorbe el sobrante.
            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: MaraSpace.s) {
                        deviceCard
                        statusGrid
                        viewerModule
                        sessionSummary
                    }
                    .padding(.horizontal, MaraSpace.l)
                    .padding(.vertical, MaraSpace.xs)
                    .frame(minHeight: geo.size.height)
                }
                .scrollIndicators(.hidden)
            }
            .background(MaraColor.background.ignoresSafeArea())
            .tabBarInset()
            .toolbar(.hidden, for: .navigationBar)
        }
        .onChange(of: immersive) { _, open in DebugConsole.post(open ? "visor inmersivo: abierto" : "visor inmersivo: cerrado", "ui") }
        .animation(.smooth(duration: 0.4), value: isExpanded)
        .animation(.smooth, value: phase)
        .animation(.smooth, value: vm.isStreaming)
        .animation(.smooth, value: vm.photos.count)
        .sensoryFeedback(.success, trigger: vm.photoCount)
        .sensoryFeedback(.impact(weight: .light), trigger: vm.isStreaming)
        .sensoryFeedback(.impact(weight: .light), trigger: vm.isSessionStarted)
        .sensoryFeedback(.impact(weight: .medium), trigger: vm.speech.isListening)
        .fullScreenCover(isPresented: $immersive) {
            ImmersiveViewer(vm: vm,
                            onMinimize: { immersive = false },
                            onClose: { vm.stopStreaming(); immersive = false })
                .navigationTransition(.zoom(sourceID: "viewer", in: viewerNamespace))
        }
        .sheet(item: $openedPhoto) { image in
            NavigationStack {
                PhotoDetail(image: image) { vm.save(image) }
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { DebugConsole.tap("cerrar captura"); openedPhoto = nil } } }
            }
            .tint(MaraColor.accent)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .onChange(of: vm.photoCount) {
            // Destello breve en el visor al llegar una foto.
            flash = true
            Task {
                try? await Task.sleep(for: .milliseconds(60))
                withAnimation(.easeOut(duration: 0.35)) { flash = false }
            }
        }
    }

    // MARK: - Tarjeta del dispositivo

    private var sessionText: String {
        switch vm.sessionState {
        case .starting: "Iniciando"
        case .started: "Activa"
        case .paused: "En pausa"
        case .stopping: "Cerrando"
        default: "Inactiva"
        }
    }

    private var deviceCard: some View {
        MaraCard(padding: MaraSpace.s + 2) {
            VStack(alignment: .leading, spacing: MaraSpace.s) {
                HStack(spacing: MaraSpace.m) {
                    Image(systemName: "eyeglasses")
                        .font(.system(size: 20))
                        .foregroundStyle(vm.hasActiveDevice ? MaraColor.accentText : MaraColor.textSecondary)
                        .frame(width: 34, height: 34)
                        .background(vm.hasActiveDevice ? MaraColor.accentSoft : MaraColor.surfaceSecondary,
                                    in: RoundedRectangle(cornerRadius: MaraRadius.s, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(device?.name ?? "Gafas").font(MaraFont.headline)
                            .foregroundStyle(MaraColor.textPrimary).lineLimit(1)
                        Text(device?.type.displayName ?? "Sin identificar")
                            .font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary).lineLimit(1)
                    }
                    Spacer(minLength: MaraSpace.s)
                    batteryReadout
                }
                if let level = device?.state.batteryLevel {
                    Capsule().fill(MaraColor.surfaceSecondary).frame(height: 5)
                        .overlay(alignment: .leading) {
                            GeometryReader { geo in
                                Capsule().fill(batteryColor(level)).frame(width: geo.size.width * CGFloat(level) / 100)
                            }
                        }
                        .accessibilityHidden(true)
                }
                HStack(alignment: .top, spacing: 0) {
                    fact("Sesión", sessionText)
                    fact("Enlace", device?.state.linkState.displayText)
                    fact("Uso", device?.state.donState.displayText)
                    fact("Carga", device?.state.chargingState.displayText)
                }
            }
        }
    }

    private var isCharging: Bool { device?.state.chargingState == .charging }

    @ViewBuilder
    private var batteryReadout: some View {
        if let level = device?.state.batteryLevel {
            HStack(spacing: 4) {
                if isCharging { Image(systemName: "bolt.fill").font(.caption).foregroundStyle(MaraColor.accentText) }
                Text("\(level)").font(MaraFont.metric).foregroundStyle(batteryColor(level)).contentTransition(.numericText())
                Text("%").font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Batería")
            .accessibilityValue("\(level) por ciento" + (isCharging ? ", cargando" : ""))
        } else {
            Text("Batería —").font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
                .accessibilityLabel("Batería no disponible")
        }
    }

    private func batteryColor(_ level: Int) -> Color {
        if isCharging { return MaraColor.accent }
        if level <= 10 { return MaraColor.danger }
        if level <= 20 { return MaraColor.warning }
        return MaraColor.accent
    }

    /// Dato etiquetado; nil se muestra como «—».
    private func fact(_ title: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
            Text(value ?? "—").font(MaraFont.subheadline.weight(.medium)).monospacedDigit()
                .foregroundStyle(value == nil ? MaraColor.textSecondary : MaraColor.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityValue(value ?? "No disponible")
    }

    // MARK: - Cuadrícula de estados

    private enum Tone { case ok, neutral, warning, danger }

    private var statusGrid: some View {
        let columns = [GridItem(.flexible(), spacing: MaraSpace.s), GridItem(.flexible())]
        return LazyVGrid(columns: columns, spacing: MaraSpace.s) {
            tile("Cámara", "video", cameraStatus.0, detail: cameraStatus.1, tone: cameraStatus.2)
            tile("Micrófono", "mic", micStatus.0, detail: nil, tone: micStatus.1)
            tile("Motion", "move.3d", motionStatus.0, detail: motionStatus.1, tone: motionStatus.2)
            tile("Temperatura", "thermometer.medium", thermalStatus.0, detail: nil, tone: thermalStatus.1)
        }
    }

    private var cameraStatus: (String, String?, Tone) {
        if vm.isStreaming { return (vm.isRecording ? "Grabando" : "En directo", "\(vm.fps) fps", vm.isRecording ? .danger : .ok) }
        if vm.hasStream { return (vm.streamStateText.prefix(1).uppercased() + vm.streamStateText.dropFirst(), nil, .warning) }
        return vm.isSessionStarted ? ("Lista", nil, .neutral) : ("Sin sesión", nil, .neutral)
    }

    private var micStatus: (String, Tone) {
        if vm.speech.lastError != nil { return ("Error", .danger) }
        if vm.speech.isListening { return ("Escuchando", .ok) }
        return vm.isSessionStarted ? ("Inactivo", .neutral) : ("Sin sesión", .neutral)
    }

    private var motionStatus: (String, String?, Tone) {
        let m = vm.motion
        if m.lastError != nil { return ("Error", nil, .danger) }
        if m.isRunning && m.hasData { return ("Activo", String(format: "%.1f m/s²", m.accel), .ok) }
        if m.isRunning { return ("Esperando", nil, .warning) }
        return vm.isSessionStarted ? ("Detenido", nil, .neutral) : ("Sin sesión", nil, .neutral)
    }

    private var thermalStatus: (String, Tone) {
        guard let level = device?.state.thermalLevel, let text = level.displayText else { return ("No disponible", .neutral) }
        switch level {
        case .none, .light: return (text, .ok)
        case .moderate: return (text, .warning)
        case .unknown: return (text, .neutral)
        default: return (text, .danger)
        }
    }

    private func color(_ tone: Tone) -> Color {
        switch tone {
        case .ok: MaraColor.accent
        case .neutral: MaraColor.textSecondary.opacity(0.6)
        case .warning: MaraColor.warning
        case .danger: MaraColor.danger
        }
    }

    private func tile(_ title: String, _ icon: String, _ value: String, detail: String?, tone: Tone) -> some View {
        MaraCard(padding: MaraSpace.s) {
            HStack(spacing: MaraSpace.s) {
                Image(systemName: icon).font(.system(size: 15))
                    .foregroundStyle(MaraColor.accentText)
                    .frame(width: 28, height: 28)
                    .background(MaraColor.accentSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Text(title).font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
                        if let detail {
                            Text("· \(detail)").font(MaraFont.caption).monospacedDigit().foregroundStyle(MaraColor.textSecondary)
                        }
                    }
                    .lineLimit(1)
                    Text(value).font(MaraFont.subheadline.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(MaraColor.textPrimary).lineLimit(1).minimumScaleFactor(0.8)
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 0)
                Circle().fill(color(tone)).frame(width: 7, height: 7)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value + (detail.map { ", \($0)" } ?? ""))
    }

    // MARK: - Módulo del visor + controles

    private var viewerModule: some View {
        MaraCard(padding: MaraSpace.s) {
            VStack(spacing: MaraSpace.s) {
                Button { DebugConsole.tap("visor: abrir pantalla completa"); immersive = true } label: {
                    preview
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.caption.weight(.semibold)).foregroundStyle(MaraColor.textPrimary)
                                .padding(7).background(.regularMaterial, in: Circle()).padding(MaraSpace.s)
                                .opacity(vm.isSessionStarted ? 1 : 0)
                        }
                }
                .buttonStyle(.plain)
                .matchedTransitionSource(id: "viewer", in: viewerNamespace)
                .disabled(!vm.isSessionStarted)
                .accessibilityLabel("Abrir visor a pantalla completa")
                .accessibilityHint(vm.hasStream ? "" : "Inicia el vídeo de las gafas")
                controls
            }
            .frame(maxHeight: .infinity)
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: - Visor

    private var preview: some View {
        // Color.clear fija la proporción; el contenido va en overlays, así que la imagen del vídeo
        // nunca altera el layout. Panorámico en espera, cuadrado y más grande con vídeo.
        Color.clear
            .frame(maxWidth: .infinity, minHeight: 120, maxHeight: .infinity)
            .overlay {
                ZStack {
                    MaraColor.surfaceSecondary
                    if let frame = vm.currentVideoFrame {
                        Image(uiImage: frame).resizable().scaledToFill().transition(.opacity)
                            .accessibilityLabel("Vídeo en directo de las gafas")
                    } else {
                        placeholder
                    }
                }
            }
            .overlay(alignment: .top) { hud }
            .overlay(alignment: .bottom) {
                LiveCaption(speech: vm.speech, compact: true)
                    .padding(.leading, MaraSpace.s).padding(.trailing, 48).padding(.bottom, MaraSpace.s)
            }
            .overlay { Color.white.opacity(flash ? 0.85 : 0).allowsHitTesting(false) }
            .clipShape(RoundedRectangle(cornerRadius: MaraRadius.m, style: .continuous))
    }

    @ViewBuilder
    private var placeholder: some View {
        switch phase {
        case .waitingGlasses:
            StateView(kind: .waiting, title: "Ponte las gafas",
                      message: "Despliégalas y despiértalas para empezar.", systemImage: "eyeglasses")
        case .ready:
            StateView(kind: .idle, title: "Gafas listas",
                      message: "Inicia una sesión para usar la cámara.", systemImage: "checkmark.circle")
        case .startingSession:
            StateView(kind: .loading, title: "Conectando…", message: "Abriendo la sesión con las gafas.", systemImage: "link")
        case .videoOff:
            StateView(kind: .idle, title: "Vídeo detenido",
                      message: "Pulsa el botón de vídeo, o haz una foto directamente.", systemImage: "video.slash")
        case .startingVideo:
            StateView(kind: .loading, title: "Iniciando vídeo…", message: "Esperando a las gafas (\(vm.streamStateText)).", systemImage: "video")
        case .live:
            EmptyView()
        }
    }

    /// HUD: FPS, resolución y duración solo mientras hay streaming.
    @ViewBuilder
    private var hud: some View {
        VStack(spacing: MaraSpace.s) {
            if let start = vm.media.recordingStartDate {
                RecordingPill(start: start).transition(.opacity)
            }
            if vm.isStreaming {
                HStack {
                    StatusPill(text: "\(vm.fps) fps · \(vm.currentVideoFrame?.pixelSizeText ?? "—")",
                               systemImage: "dot.radiowaves.left.and.right")
                    Spacer()
                    streamTimer
                }
                .transition(.opacity)
            } else if vm.hasStream, vm.currentVideoFrame != nil {
                StatusPill(text: "En pausa", systemImage: "pause.fill", tint: MaraColor.warning)
                    .transition(.opacity)
            }
            if vm.isCapturingPhoto {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Capturando…" + (vm.photoProgress.map { " \(Int($0 * 100)) %" } ?? "")).font(MaraFont.caption).monospacedDigit().foregroundStyle(MaraColor.textPrimary)
                }
                .padding(.horizontal, MaraSpace.m).padding(.vertical, 7)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().stroke(MaraColor.stroke, lineWidth: 1))
                .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(MaraSpace.m)
    }

    @ViewBuilder
    private var streamTimer: some View {
        if let start = vm.streamStartDate {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let t = Int(context.date.timeIntervalSince(start))
                StatusPill(text: String(format: "%02d:%02d", t / 60, t % 60), systemImage: "timer")
                    .monospacedDigit()
            }
        }
    }

    // MARK: - Controles (dentro del módulo)

    @ViewBuilder
    private var controls: some View {
        if !vm.hasSession {
            Button { DebugConsole.tap("iniciar sesión"); vm.startSession() } label: {
                Label("Iniciar sesión", systemImage: "link")
            }
            .buttonStyle(MaraPrimaryButtonStyle())
            .disabled(!vm.hasActiveDevice)
        } else {
            HStack(spacing: MaraSpace.xs) {
                Button {
                    DebugConsole.tap(vm.hasStream ? "detener vídeo" : "iniciar vídeo")
                    if vm.hasStream { vm.stopStreaming() } else { Task { await vm.startStreaming() } }
                } label: {
                    Label(vm.hasStream ? "Detener" : "Vídeo", systemImage: vm.hasStream ? "stop.fill" : "video.fill")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(ModuleButtonStyle(isActive: vm.hasStream))
                .disabled(!vm.isSessionStarted || vm.isStreamTransitioning || vm.media.isAudioBusy)
                .accessibilityLabel(vm.hasStream ? "Detener vídeo" : "Iniciar vídeo")

                Button { DebugConsole.tap(vm.isRecording ? "detener grabación" : "grabar vídeo"); vm.toggleRecording() } label: {
                    Label(vm.isRecording ? "Parar" : "Grabar", systemImage: vm.isRecording ? "stop.circle.fill" : "record.circle")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(ModuleButtonStyle(isRecording: vm.isRecording))
                .disabled(!vm.isStreaming && !vm.isRecording)
                .accessibilityLabel(vm.isRecording ? "Detener grabación" : "Grabar vídeo")

                Button { DebugConsole.tap("hacer foto"); vm.takePhoto() } label: {
                    Label("Foto", systemImage: "camera.fill")
                }
                .buttonStyle(ModuleButtonStyle(isProminent: true))
                .disabled(!vm.isSessionStarted || vm.isCapturingPhoto)
                .accessibilityLabel("Hacer foto")

                Button { DebugConsole.tap(vm.speech.isListening ? "detener voz" : "iniciar voz"); Task { await vm.toggleSpeech() } } label: {
                    Label(vm.speech.isListening ? "Parar" : "Voz", systemImage: vm.speech.isListening ? "waveform" : "mic.fill")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(ModuleButtonStyle(isActive: vm.speech.isListening))
                .disabled((!vm.isSessionStarted && !vm.speech.isListening) || vm.media.isAudioBusy)
                .accessibilityLabel(vm.speech.isListening ? "Detener escucha" : "Iniciar escucha")
            }
        }
    }

    // MARK: - Resumen de la sesión

    private var sessionSummary: some View {
        MaraCard(padding: MaraSpace.s + 2) {
            VStack(alignment: .leading, spacing: MaraSpace.s) {
                HStack(alignment: .top, spacing: 0) {
                    fact("Duración", nil).overlay(alignment: .leading) { durationValue }
                    fact("Capturas", "\(vm.photos.count)")
                    fact("Conexión", device?.state.linkState.displayText)
                }
                if !vm.photos.isEmpty && !isExpanded {
                    ScrollView(.horizontal) {
                        HStack(spacing: MaraSpace.s) {
                            ForEach(Array(vm.photos.prefix(8).enumerated()), id: \.offset) { _, image in
                                Button { DebugConsole.tap("abrir captura"); openedPhoto = image } label: {
                                    Image(uiImage: image).resizable().scaledToFill()
                                        .frame(width: 40, height: 40)
                                        .clipShape(RoundedRectangle(cornerRadius: MaraRadius.s, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: MaraRadius.s, style: .continuous).stroke(MaraColor.stroke, lineWidth: 1))
                                }
                                .buttonStyle(MaraPlainButtonStyle())
                                .accessibilityLabel("Abrir captura")
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
        }
    }

    /// Duración de la sesión actual, con cifras monoespaciadas. «—» si no hay sesión iniciada.
    private var durationValue: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Duración").font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
            if let start = vm.sessionStartDate {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let t = max(0, Int(context.date.timeIntervalSince(start)))
                    Text(t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, (t / 60) % 60, t % 60)
                                   : String(format: "%02d:%02d", t / 60, t % 60))
                        .font(MaraFont.subheadline.weight(.medium)).monospacedDigit()
                        .foregroundStyle(MaraColor.textPrimary)
                }
            } else {
                Text("—").font(MaraFont.subheadline.weight(.medium)).foregroundStyle(MaraColor.textSecondary)
            }
        }
        .background(MaraColor.surface)
    }
}

/// Botón compacto de módulo: icono y etiqueta, 44 pt de alto.
private struct ModuleButtonStyle: ButtonStyle {
    var isActive = false
    var isProminent = false
    var isRecording = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let filled = isActive || isProminent || isRecording
        configuration.label
            .font(MaraFont.caption.weight(.semibold))
            .labelStyle(.titleAndIcon)
            .foregroundStyle(isRecording ? Color.white : (filled ? MaraColor.onAccent : MaraColor.textPrimary))
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(isRecording ? MaraColor.danger : (filled ? MaraColor.accent : MaraColor.surfaceSecondary),
                        in: RoundedRectangle(cornerRadius: MaraRadius.s, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: MaraRadius.s, style: .continuous).stroke(MaraColor.stroke, lineWidth: 1))
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.smooth(duration: 0.18), value: configuration.isPressed)
    }
}
