import MWDATCore
import SwiftUI

/// Pantalla de bienvenida y registro con las gafas.
struct ConnectView: View {
    let viewModel: WearablesViewModel

    private var isRegistering: Bool { viewModel.registrationState == .registering }

    var body: some View {
        VStack(spacing: MaraSpace.xl) {
            Spacer()

            VStack(spacing: MaraSpace.l) {
                ZStack {
                    Circle().fill(MaraColor.accentSoft).frame(width: 104, height: 104)
                    Circle().stroke(MaraColor.accent.opacity(0.35), lineWidth: 1).frame(width: 104, height: 104)
                    Image(systemName: "eyeglasses")
                        .font(.system(size: 42, weight: .light))
                        .foregroundStyle(MaraColor.accentText)
                        .symbolEffect(.pulse, isActive: isRegistering)
                }
                VStack(spacing: MaraSpace.xs) {
                    Text("Mara Lens").font(MaraFont.largeTitle).foregroundStyle(MaraColor.textPrimary)
                    Text("Tus gafas, en directo.").font(MaraFont.body).foregroundStyle(MaraColor.textSecondary)
                }
            }

            HStack(spacing: MaraSpace.s) {
                StatusPill(text: viewModel.registrationState.displayText,
                           tint: isRegistering ? MaraColor.warning : MaraColor.textSecondary)
                StatusPill(text: "\(viewModel.devices.count) dispositivos", systemImage: "eyeglasses",
                           tint: MaraColor.textSecondary)
            }

            Spacer()

            VStack(spacing: MaraSpace.m) {
                Button { DebugConsole.tap("conectar gafas"); viewModel.connectGlasses() } label: {
                    if isRegistering {
                        HStack(spacing: MaraSpace.s) { ProgressView().tint(MaraColor.onAccent); Text("Conectando…") }
                    } else {
                        Label("Conectar gafas", systemImage: "link")
                    }
                }
                .buttonStyle(MaraPrimaryButtonStyle())
                .disabled(isRegistering)
                .sensoryFeedback(.impact(weight: .medium), trigger: isRegistering)

                Text("Se abrirá Meta AI para confirmar la conexión.")
                    .font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
            }
        }
        .padding(MaraSpace.xl)
        .animation(.smooth, value: viewModel.registrationState)
    }
}
