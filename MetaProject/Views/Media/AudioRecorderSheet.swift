import SwiftUI

/// Grabación de audio independiente con el micrófono de las gafas.
struct AudioRecorderSheet: View {
    let media: MediaCenter
    let camera: CameraViewModel
    @Environment(\.dismiss) private var dismiss

    private var audio: AudioRecorderService { media.audio }

    /// El perfil manos libres y el stream de las gafas no deben usarse a la vez (el SDK exige abrir antes la ruta de audio).
    private var blockedReason: String? {
        if camera.hasStream { return "Detén el vídeo en directo antes de grabar audio." }
        if camera.speech.isListening { return "Detén la voz antes de grabar audio." }
        if media.isRecordingVideo { return "Detén la grabación de vídeo antes de grabar audio." }
        return nil
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: MaraSpace.l) {
                MaraCard {
                    VStack(spacing: MaraSpace.m) {
                        if let start = audio.startDate {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                Text(clockText(context.date.timeIntervalSince(start)))
                                    .font(.system(size: 44, weight: .semibold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(MaraColor.textPrimary)
                            }
                            RecordingPill(start: start, label: "GRABANDO")
                            if let input = audio.inputName {
                                Label(input, systemImage: "eyeglasses").font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
                            }
                        } else if audio.state == .preparing {
                            ProgressView("Conectando con el micrófono de las gafas…").tint(MaraColor.accent)
                        } else {
                            Image(systemName: "mic").font(.system(size: 36, weight: .light)).foregroundStyle(MaraColor.accentText)
                            Text("Usa el micrófono de las gafas por Bluetooth (manos libres). Mono, calidad de voz.")
                                .font(MaraFont.subheadline).foregroundStyle(MaraColor.textSecondary).multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, MaraSpace.s)
                }
                if let message = blockedReason ?? audio.lastError {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(MaraFont.caption).foregroundStyle(MaraColor.warning).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button {
                    DebugConsole.tap(audio.state == .recording ? "audio: detener y guardar" : "audio: empezar a grabar")
                    if audio.state == .recording { media.stopAudioRecording() }
                    else { Task { await media.startAudioRecording(blockedReason: blockedReason) } }
                } label: {
                    Label(audio.state == .recording ? "Detener y guardar" : "Empezar a grabar",
                          systemImage: audio.state == .recording ? "stop.fill" : "record.circle")
                }
                .buttonStyle(MaraPrimaryButtonStyle())
                .disabled(audio.state == .preparing || (audio.state == .idle && blockedReason != nil))
                Spacer()
            }
            .padding(MaraSpace.l)
            .background(MaraColor.background.ignoresSafeArea())
            .navigationTitle("Grabar audio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() }.disabled(audio.isBusy) }
            }
        }
        .tint(MaraColor.accent)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(audio.isBusy)
        .animation(.smooth, value: audio.state)
        .sensoryFeedback(.impact(weight: .medium), trigger: audio.state)
    }
}
