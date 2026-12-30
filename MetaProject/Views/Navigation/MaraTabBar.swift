import SwiftUI

/// Secciones principales de la app.
enum AppTab: Hashable, CaseIterable {
    case home, vision, library, device

    var systemImage: String {
        switch self {
        case .home: "house"
        case .vision: "eye"
        case .library: "photo.on.rectangle"
        case .device: "eyeglasses"
        }
    }

    /// Solo para VoiceOver: la barra no muestra etiquetas.
    var accessibilityTitle: LocalizedStringKey {
        switch self {
        case .home: "Inicio"
        case .vision: "Visión IA"
        case .library: "Biblioteca"
        case .device: "Dispositivo"
        }
    }
}

/// Barra inferior flotante en forma de cápsula (Liquid Glass), solo con iconos SF Symbols.
struct MaraTabBar: View {
    /// Alto de la cápsula (44 + 2×4 de relleno) más el margen inferior.
    static let reservedHeight: CGFloat = 44 + 8 + MaraSpace.xs + MaraSpace.xs

    @Binding var selection: AppTab
    @Namespace private var indicator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GlassEffectContainer {
            HStack(spacing: 0) {
                ForEach(AppTab.allCases, id: \.self) { tab in
                    button(for: tab)
                }
            }
            .padding(4)
            .glassEffect(.regular, in: .capsule)
        }
        .overlay(Capsule().stroke(MaraColor.stroke, lineWidth: 1))
        .frame(maxWidth: 300)
        .padding(.horizontal, MaraSpace.xl)
        .padding(.bottom, MaraSpace.xs)
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
    }

    private func button(for tab: AppTab) -> some View {
        let isSelected = selection == tab
        return Button {
            DebugConsole.tap("barra: \(tab)")
            guard selection != tab else { return }
            withAnimation(reduceMotion ? .none : .smooth(duration: 0.35)) { selection = tab }
        } label: {
            Image(systemName: tab.systemImage)
                .font(.system(size: 19, weight: isSelected ? .semibold : .regular))
                .symbolVariant(isSelected ? .fill : .none)
                .foregroundStyle(isSelected ? MaraColor.accentText : MaraColor.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(MaraColor.accent.opacity(0.18))
                            .overlay(Capsule().stroke(MaraColor.accent.opacity(0.45), lineWidth: 1))
                            .matchedGeometryEffect(id: "indicator", in: indicator)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.accessibilityTitle)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension View {
    /// Reserva en el layout el hueco de la barra flotante (que se superpone desde `MainTabsView`).
    /// Hay que aplicarlo dentro de cada pantalla: un inset fuera del `NavigationStack` no le llega.
    func tabBarInset() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: MaraTabBar.reservedHeight) }
    }
}

#Preview {
    @Previewable @State var tab: AppTab = .home
    ZStack(alignment: .bottom) {
        MaraColor.background.ignoresSafeArea()
        MaraTabBar(selection: $tab)
    }
}
