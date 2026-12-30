import SwiftUI

/// Cabecera común a todas las secciones: estado de conexión, marca y menú de sesión.
struct MaraHeader: View {
    let vm: CameraViewModel
    let wearablesViewModel: WearablesViewModel

    var body: some View {
        ZStack {
            HStack(spacing: 6) {
                Image("MaraMark")
                    .renderingMode(.template)
                    .resizable().scaledToFit()
                    .frame(height: 15)
                    .foregroundStyle(MaraColor.accent)
                    .accessibilityHidden(true)
                Text("Mara Lens").font(MaraFont.headline).foregroundStyle(MaraColor.textPrimary)
            }
            HStack {
                StatusPill(text: vm.hasActiveDevice ? "Conectadas" : "Sin conexión",
                           tint: vm.hasActiveDevice ? MaraColor.accent : MaraColor.textSecondary)
                    .accessibilityElement(children: .combine)
                Spacer()
                menu
            }
        }
        .padding(.horizontal, MaraSpace.l)
        .frame(height: 44)
        .background(MaraColor.background.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) { Rectangle().fill(MaraColor.stroke).frame(height: 1) }
    }

    private var menu: some View {
        Menu {
            Button("Terminar sesión", systemImage: "stop.circle", role: .destructive) { DebugConsole.tap("menú: terminar sesión"); vm.endSession() }
                .disabled(!vm.hasSession)
            Button("Desconectar gafas", systemImage: "eyeglasses", role: .destructive) {
                DebugConsole.tap("menú: desconectar gafas")
                wearablesViewModel.disconnectGlasses()
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 20))
                .foregroundStyle(MaraColor.accentText)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Más opciones")
    }
}
