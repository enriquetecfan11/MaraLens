import MWDATCore
import SwiftUI

@main
struct MetaProjectApp: App {
    @State private var wearablesViewModel: WearablesViewModel

    init() {
        // Paso obligatorio: configurar el SDK UNA vez, antes de usar Wearables.shared.
        // Lee la sección MWDAT del Info.plist.
        do {
            try Wearables.configure()
        } catch {
            DebugConsole.post("error: no se pudo configurar el SDK de Wearables: \(error)", "sdk", level: .error)
        }
        _wearablesViewModel = State(wrappedValue: WearablesViewModel(wearables: Wearables.shared))
    }

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: wearablesViewModel)
        }
    }
}
