import SwiftUI

// MARK: - Tarjeta

struct MaraCard<Content: View>: View {
    var padding: CGFloat = MaraSpace.m
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(MaraColor.surface, in: RoundedRectangle(cornerRadius: MaraRadius.l, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: MaraRadius.l, style: .continuous).stroke(MaraColor.stroke, lineWidth: 1))
    }
}

// MARK: - Píldora de estado

struct StatusPill: View {
    let text: String
    var systemImage: String? = nil
    var tint: Color = MaraColor.accent

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage).font(.caption2.weight(.semibold)).foregroundStyle(tint)
            } else {
                Circle().fill(tint).frame(width: 7, height: 7)
            }
            Text(text).font(MaraFont.caption).foregroundStyle(MaraColor.textPrimary).lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(MaraColor.stroke, lineWidth: 1))
    }
}

// MARK: - Botones

/// Botón principal: relleno Mara Teal.
struct MaraPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(MaraFont.headline)
            .foregroundStyle(isEnabled ? MaraColor.onAccent : MaraColor.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .frame(minHeight: 46)
            .background(isEnabled ? MaraColor.accent : MaraColor.surfaceSecondary,
                        in: RoundedRectangle(cornerRadius: MaraRadius.m, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.smooth(duration: 0.2), value: configuration.isPressed)
    }
}

/// Botón secundario: material translúcido.
struct MaraSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(MaraFont.headline)
            .foregroundStyle(MaraColor.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .frame(minHeight: 46)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: MaraRadius.m, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: MaraRadius.m, style: .continuous).stroke(MaraColor.stroke, lineWidth: 1))
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.smooth(duration: 0.2), value: configuration.isPressed)
    }
}

/// Botón circular con icono (material).
struct MaraCircleButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var isActive = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(isActive ? MaraColor.onAccent : MaraColor.textPrimary)
            .frame(width: 44, height: 44)
            .background {
                if isActive { Circle().fill(MaraColor.accent) } else { Circle().fill(.regularMaterial) }
            }
            .overlay(Circle().stroke(MaraColor.stroke, lineWidth: 1))
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.smooth(duration: 0.2), value: configuration.isPressed)
    }
}

/// Botón sin adornos (miniaturas, filas) con un leve efecto al pulsar.
struct MaraPlainButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.smooth(duration: 0.18), value: configuration.isPressed)
    }
}

/// Disparador de cámara.
struct ShutterButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            Circle().stroke(MaraColor.textPrimary.opacity(0.85), lineWidth: 3).frame(width: 60, height: 60)
            Circle().fill(MaraColor.textPrimary).frame(width: 48, height: 48)
                .scaleEffect(configuration.isPressed ? 0.86 : 1)
        }
        .opacity(isEnabled ? 1 : 0.35)
        .animation(.smooth(duration: 0.18), value: configuration.isPressed)
    }
}

// MARK: - Estados vacíos, de espera, carga y error

struct StateView: View {
    enum Kind { case idle, waiting, loading, error }

    let kind: Kind
    let title: String
    let message: String
    var systemImage: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: MaraSpace.s) {
            ZStack {
                if kind == .loading {
                    ProgressView().controlSize(.large).tint(MaraColor.accent)
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(kind == .error ? MaraColor.danger : MaraColor.accentText)
                        .symbolEffect(.pulse, isActive: kind == .waiting)
                }
            }
            .frame(height: 38)
            VStack(spacing: 2) {
                Text(title).font(MaraFont.headline).foregroundStyle(MaraColor.textPrimary)
                Text(message).font(MaraFont.subheadline).foregroundStyle(MaraColor.textSecondary)
                    .multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(MaraColor.accent)
                    .foregroundStyle(MaraColor.onAccent)
                    .padding(.top, MaraSpace.xs)
            }
        }
        .padding(MaraSpace.l)
        .frame(maxWidth: .infinity)
        .transition(.opacity.combined(with: .scale(scale: 0.97)))
    }
}

// MARK: - Avisos

struct ErrorBanner: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: MaraSpace.m) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(MaraColor.warning)
            Text(message).font(MaraFont.subheadline).foregroundStyle(MaraColor.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onDismiss) {
                Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(MaraColor.textSecondary)
            }
        }
        .padding(MaraSpace.m)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: MaraRadius.m, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: MaraRadius.m, style: .continuous).stroke(MaraColor.stroke, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }
}

struct ToastPill: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "checkmark.circle.fill")
            .font(MaraFont.subheadline.weight(.medium))
            .foregroundStyle(MaraColor.textPrimary)
            .symbolRenderingMode(.multicolor)
            .padding(.horizontal, MaraSpace.m).padding(.vertical, MaraSpace.s)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().stroke(MaraColor.stroke, lineWidth: 1))
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }
}

// MARK: - Métrica

/// Tarjeta de métrica. Si el valor es nil se muestra «—» y se anuncia como «No disponible».
struct MetricTile: View {
    let title: String
    let value: String?
    var unit: String = ""

    var body: some View {
        MaraCard(padding: MaraSpace.m) {
            VStack(alignment: .leading, spacing: MaraSpace.xs) {
                Text(title).font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(value ?? "—")
                        .font(MaraFont.metric)
                        .foregroundStyle(value == nil ? MaraColor.textSecondary : MaraColor.textPrimary)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if value != nil, !unit.isEmpty {
                        Text(unit).font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value.map { "\($0) \(unit)" } ?? "No disponible")
    }
}

// MARK: - Microanimaciones

/// Punto de estado con onda que se expande (respeta «Reducir movimiento»).
struct PulsingDot: View {
    var color: Color = MaraColor.accent
    var isActive = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        ZStack {
            if isActive && !reduceMotion {
                Circle().fill(color.opacity(0.4)).frame(width: 8, height: 8)
                    .scaleEffect(pulse ? 2.4 : 1).opacity(pulse ? 0 : 1)
            }
            Circle().fill(color).frame(width: 8, height: 8)
        }
        .frame(width: 18, height: 18)
        .onAppear {
            guard isActive, !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.3).repeatForever(autoreverses: false)) { pulse = true }
        }
        .accessibilityHidden(true)
    }
}

/// Tres puntos que indican «escribiendo» mientras llega la transcripción.
struct TypingDots: View {
    var color: Color = MaraColor.accentText
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            Text("…").foregroundStyle(color)
        } else {
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                HStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { i in
                        Circle().fill(color).frame(width: 5, height: 5)
                            .opacity(0.35 + 0.65 * max(0, sin(t * 5 - Double(i) * 0.8)))
                    }
                }
            }
        }
    }
}

/// Barras de audio animadas dentro del micrófono mientras se escucha.
struct AudioBars: View {
    var color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 4) {
                ForEach(0..<5, id: \.self) { i in
                    let level = reduceMotion ? 0.6 : 0.35 + 0.65 * abs(sin(t * 3.2 + Double(i) * 0.9))
                    Capsule().fill(color).frame(width: 4, height: 26 * level)
                }
            }
            .frame(height: 26)
        }
        .accessibilityHidden(true)
    }
}

extension View {
    /// Elige entre el botón principal y el secundario según el estado, sin envolver los estilos
    /// (envolverlos hace que `@Environment(\.isEnabled)` se lea fuera de una vista).
    @ViewBuilder
    func maraButton(primary: Bool) -> some View {
        if primary { buttonStyle(MaraPrimaryButtonStyle()) } else { buttonStyle(MaraSecondaryButtonStyle()) }
    }
}
