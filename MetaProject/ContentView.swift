import MWDATCore
import SwiftUI

/// Raíz de la app: pantalla de conexión o secciones principales, según el registro.
struct ContentView: View {
    var viewModel: WearablesViewModel
    /// La pantalla de permisos se muestra una vez, nada más conectar.
    @AppStorage("permissions.onboardingDone") private var permissionsDone = false

    var body: some View {
        ZStack {
            MaraColor.background.ignoresSafeArea()
            if viewModel.registrationState == .registered {
                if permissionsDone {
                    MainTabsView(wearables: Wearables.shared, wearablesViewModel: viewModel)
                        .transition(.opacity)
                } else {
                    PermissionsView { permissionsDone = true }
                        .transition(.opacity)
                }
            } else {
                ConnectView(viewModel: viewModel).transition(.opacity)
            }
        }
        .animation(.smooth, value: viewModel.registrationState == .registered)
        .animation(.smooth, value: permissionsDone)
        .tint(MaraColor.accent)
        .onOpenURL { DebugConsole.post("URL recibida: \($0.absoluteString)", "sdk"); viewModel.handleURL($0) }
        .onAppear { DebugConsole.startSystemObservers() }
        .onChange(of: viewModel.registrationState) { old, new in DebugConsole.post("registro: \(old.displayText) → \(new.displayText)", "sdk") }
        // Escucha las peticiones de emparejamiento Wi-Fi Aware mientras la vista exista.
        .task { await viewModel.observeWiFiAwarePairingUpdates() }
        .sheet(item: Binding(
            get: { viewModel.pendingWiFiAwarePairing },
            set: { viewModel.pendingWiFiAwarePairing = $0 }
        )) { pairing in
            WiFiAwarePairingView(handle: pairing.handle)
                .interactiveDismissDisabled()
        }
        .alert("Algo ha ido mal", isPresented: Binding(
            get: { viewModel.showError }, set: { _ in viewModel.dismissError() }
        )) {
            Button("OK") { viewModel.dismissError() }
        } message: {
            Text(viewModel.errorMessage)
        }
    }
}
