import MWDATCore
import SwiftUI

/// Hoja que muestra el código de emparejamiento Wi-Fi Aware y pide confirmar.
struct WiFiAwarePairingView: View {
    let handle: WiFiAwarePairingHandle
    @State private var isPairing = false

    var body: some View {
        VStack(spacing: MaraSpace.xl) {
            VStack(spacing: MaraSpace.s) {
                Image(systemName: "wifi").font(.system(size: 34, weight: .light)).foregroundStyle(MaraColor.accentText)
                Text("Configurar Wi‑Fi Aware").font(MaraFont.title).foregroundStyle(MaraColor.textPrimary)
                Text("Conecta con tus gafas por Wi‑Fi. Es una configuración rápida, solo la primera vez.")
                    .font(MaraFont.subheadline).foregroundStyle(MaraColor.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, MaraSpace.xl)

            MaraCard {
                VStack(spacing: MaraSpace.s) {
                    Text("Introduce este código cuando se te pida")
                        .font(MaraFont.caption).foregroundStyle(MaraColor.textSecondary)
                    Text(handle.pairingCode)
                        .font(.system(size: 36, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(MaraColor.textPrimary)
                        .kerning(4)
                }
                .frame(maxWidth: .infinity)
            }

            Spacer()

            if isPairing {
                VStack(spacing: MaraSpace.s) {
                    ProgressView().tint(MaraColor.accent)
                    Text("Emparejando…").font(MaraFont.subheadline).foregroundStyle(MaraColor.textSecondary)
                }
                .padding(.bottom, MaraSpace.l)
            } else {
                VStack(spacing: MaraSpace.s) {
                    Button("Continuar") {
                        DebugConsole.tap("wi-fi aware: continuar")
                        isPairing = true
                        handle.confirm()
                    }
                    .buttonStyle(MaraPrimaryButtonStyle())
                    Button("Cancelar", role: .destructive) { DebugConsole.tap("wi-fi aware: cancelar"); handle.cancel() }
                        .buttonStyle(MaraSecondaryButtonStyle())
                }
            }
        }
        .padding(MaraSpace.xl)
        .background(MaraColor.background.ignoresSafeArea())
        .animation(.smooth, value: isPairing)
        .sensoryFeedback(.impact(weight: .medium), trigger: isPairing)
        .presentationDetents([.medium, .large])
    }
}
