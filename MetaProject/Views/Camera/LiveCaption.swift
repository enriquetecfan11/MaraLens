import SwiftUI

/// Subtítulos en directo sobre el visor: lo que se está reconociendo (en turquesa) y las últimas frases.
/// Solo aparece mientras la escucha está activa, haya o no vídeo detrás.
struct LiveCaption: View {
    let speech: SpeechMonitor
    var compact = false

    private var recent: String { speech.lines.suffix(2).joined(separator: " ") }

    var body: some View {
        if let error = speech.lastError {
            caption { Label(error, systemImage: "waveform.slash").foregroundStyle(MaraColor.warning) }
        } else if speech.isListening {
            caption {
                if speech.partial.isEmpty && recent.isEmpty {
                    HStack(spacing: MaraSpace.s) {
                        AudioBars(color: MaraColor.accent).scaleEffect(0.55).frame(width: 30, height: 16)
                        Text("Escuchando…").foregroundStyle(MaraColor.textSecondary)
                    }
                } else {
                    let done = Text(verbatim: recent.isEmpty ? "" : recent + " ").foregroundStyle(MaraColor.textPrimary)
                    let live = Text(verbatim: speech.partial).foregroundStyle(MaraColor.accentText)
                    Text("\(done)\(live)")
                        .contentTransition(.opacity)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Transcripción")
            .accessibilityValue(speech.partial.isEmpty ? recent : speech.partial)
        }
    }

    private func caption<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .font(MaraFont.subheadline)
            .lineLimit(compact ? 2 : 3)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, MaraSpace.m).padding(.vertical, MaraSpace.s)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: MaraRadius.s, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: MaraRadius.s, style: .continuous).stroke(MaraColor.stroke, lineWidth: 1))
            .animation(.smooth(duration: 0.2), value: speech.partial)
            .animation(.smooth(duration: 0.2), value: speech.lines.count)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}
