import SwiftUI

/// Indicador de grabación: punto rojo, «REC» y duración con cifras monoespaciadas.
struct RecordingPill: View {
    let start: Date
    var label = "REC"

    var body: some View {
        HStack(spacing: 2) {
            PulsingDot(color: MaraColor.danger)
            Text(label).font(MaraFont.caption.weight(.bold)).foregroundStyle(MaraColor.danger)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let t = max(0, Int(context.date.timeIntervalSince(start)))
                Text(String(format: "%02d:%02d", t / 60, t % 60))
                    .font(MaraFont.caption).monospacedDigit().foregroundStyle(MaraColor.textPrimary)
            }
        }
        .padding(.leading, MaraSpace.xs).padding(.trailing, MaraSpace.m).padding(.vertical, 2)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(MaraColor.danger.opacity(0.5), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Grabando")
    }
}
