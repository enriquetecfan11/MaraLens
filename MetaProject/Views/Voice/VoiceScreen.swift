import SwiftUI

/// Sección Voz: transcripción, indicador de escucha y control de activación.
struct VoiceScreen: View {
    let vm: CameraViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var monitor: SpeechMonitor { vm.speech }

    var body: some View {
        VStack(spacing: 0) {
            transcript
            micControl
        }
        .background(MaraColor.background.ignoresSafeArea())
        .tabBarInset()
        .navigationTitle("Voz")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let locale = monitor.locale {
                ToolbarItem(placement: .topBarTrailing) {
                    StatusPill(text: localizedLanguageName(locale), systemImage: "globe")
                }
            }
        }
        .animation(.smooth, value: monitor.isListening)
        .animation(.smooth, value: monitor.lines.count)
        .animation(.smooth, value: monitor.partial)
        .animation(.smooth, value: monitor.lastError)
        .sensoryFeedback(.impact(weight: .medium), trigger: monitor.isListening)
    }

    // MARK: - Transcripción

    @ViewBuilder
    private var transcript: some View {
        if let error = monitor.lastError {
            Spacer()
            StateView(kind: .error, title: "La voz no responde", message: error, systemImage: "waveform.slash")
            Spacer()
        } else if monitor.lines.isEmpty && monitor.partial.isEmpty {
            Spacer()
            emptyState
            Spacer()
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: MaraSpace.m) {
                    ForEach(Array(monitor.lines.enumerated()), id: \.offset) { _, line in
                        bubble(line, isPartial: false)
                    }
                    if !monitor.partial.isEmpty { bubble(monitor.partial, isPartial: true) }
                }
                .padding(MaraSpace.l)
            }
            .defaultScrollAnchor(.bottom)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if monitor.isListening {
            StateView(kind: .waiting, title: "Escuchando…",
                      message: "Habla con las gafas puestas y verás la transcripción aquí.", systemImage: "waveform")
        } else if vm.isSessionStarted {
            StateView(kind: .idle, title: "Listo para dictar",
                      message: "Activa la escucha para transcribir lo que digas.", systemImage: "mic")
        } else {
            StateView(kind: .waiting, title: "Sin sesión",
                      message: "Inicia una sesión en Cámara para usar la voz.", systemImage: "eyeglasses")
        }
    }

    private func bubble(_ text: String, isPartial: Bool) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: MaraSpace.s) {
            Text(text)
                .font(MaraFont.body)
                .foregroundStyle(isPartial ? MaraColor.accentText : MaraColor.textPrimary)
                .contentTransition(.opacity)
            if isPartial { TypingDots() }
        }
        .padding(MaraSpace.m)
        .background(isPartial ? MaraColor.accentSoft : MaraColor.surface,
                    in: RoundedRectangle(cornerRadius: MaraRadius.m, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: MaraRadius.m, style: .continuous).stroke(MaraColor.stroke, lineWidth: 1))
        .transition(.opacity.combined(with: .move(edge: .bottom)))
        .animation(.smooth(duration: 0.25), value: text)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isPartial ? "Transcribiendo: \(text)" : text)
    }

    // MARK: - Control de micrófono

    private var micControl: some View {
        VStack(spacing: MaraSpace.s) {
            Button { DebugConsole.tap(monitor.isListening ? "voz: detener escucha" : "voz: iniciar escucha"); Task { await vm.toggleSpeech() } } label: {
                ZStack {
                    if monitor.isListening && !reduceMotion {
                        // Ondas que se expanden mientras escucha.
                        Circle().fill(MaraColor.accent.opacity(0.25)).frame(width: 64, height: 64)
                            .phaseAnimator([false, true]) { view, expanded in
                                view.scaleEffect(expanded ? 1.6 : 1).opacity(expanded ? 0 : 1)
                            } animation: { _ in .easeOut(duration: 1.4) }
                    }
                    Circle().fill(monitor.isListening ? MaraColor.accent : Color.clear)
                        .background(.regularMaterial, in: Circle())
                        .overlay(Circle().stroke(MaraColor.stroke, lineWidth: 1))
                        .frame(width: 64, height: 64)
                    if monitor.isListening {
                        AudioBars(color: MaraColor.onAccent).transition(.scale.combined(with: .opacity))
                    } else {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(MaraColor.textPrimary)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(height: 88)
            }
            .buttonStyle(MaraPlainButtonStyle())
            .accessibilityLabel(monitor.isListening ? "Detener escucha" : "Iniciar escucha")
            .disabled(!vm.isSessionStarted && !monitor.isListening)
            .opacity(!vm.isSessionStarted && !monitor.isListening ? 0.4 : 1)

            Text(monitor.isListening ? "Toca para detener" : "Toca para escuchar")
                .font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
        }
        .padding(.vertical, MaraSpace.s)
        .frame(maxWidth: .infinity)
        .background(MaraColor.background)
    }
}
