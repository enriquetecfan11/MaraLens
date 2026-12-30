import Foundation
import MWDATCore
import Observation

/// Estado global de las gafas: registro con Meta AI y dispositivos disponibles.
@Observable
@MainActor
final class WearablesViewModel {
    var registrationState: RegistrationState
    var devices: [DeviceIdentifier]
    var showError = false
    var errorMessage = ""

    /// Emparejamiento Wi-Fi Aware pendiente (muestra el código en una hoja).
    var pendingWiFiAwarePairing: PendingWiFiAwarePairing? {
        get { pairingViewModel.pendingPairing }
        set { pairingViewModel.pendingPairing = newValue }
    }

    @ObservationIgnored private let wearables: WearablesInterface
    @ObservationIgnored private let pairingViewModel: WiFiAwarePairingViewModel
    @ObservationIgnored private var registrationTask: Task<Void, Never>?
    @ObservationIgnored private var devicesTask: Task<Void, Never>?

    init(wearables: WearablesInterface) {
        self.wearables = wearables
        self.pairingViewModel = WiFiAwarePairingViewModel(pairingUpdates: wearables.wiFiAwarePairingUpdates)
        self.registrationState = wearables.registrationState
        self.devices = wearables.devices

        // Los streams emiten el valor actual y cada cambio posterior.
        // Los escuchamos desde el principio para no perder eventos del MockDevice.
        registrationTask = Task { [weak self] in
            for await state in wearables.registrationStateStream() {
                self?.registrationState = state
            }
        }
        devicesTask = Task { [weak self] in
            for await devices in wearables.devicesStream() {
                self?.devices = devices
            }
        }
    }

    isolated deinit {
        registrationTask?.cancel()
        devicesTask?.cancel()
    }

    /// Inicia el registro: abre la app Meta AI para que el usuario autorice esta app.
    /// Al terminar, Meta AI vuelve a nuestra app mediante el esquema URL (metaproject://).
    func connectGlasses() {
        guard registrationState != .registering else { return }
        Task {
            do {
                try await wearables.startRegistration()
            } catch let error as RegistrationError {
                showError(error.description)
            } catch {
                showError(error.localizedDescription)
            }
        }
    }

    /// Anula el registro de la app con las gafas.
    func disconnectGlasses() {
        Task {
            do {
                try await wearables.startUnregistration()
            } catch let error as UnregistrationError {
                showError(error.description)
            } catch {
                showError(error.localizedDescription)
            }
        }
    }

    /// Recibe la URL de vuelta desde Meta AI y se la pasa al SDK para completar el registro.
    func handleURL(_ url: URL) {
        // Ignoramos URLs que no sean del SDK.
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.queryItems?.contains(where: { $0.name == "metaWearablesAction" }) == true
        else { return }
        Task {
            do {
                _ = try await wearables.handleUrl(url)
            } catch let error as RegistrationError {
                showError(error.description)
            } catch {
                showError(error.localizedDescription)
            }
        }
    }

    /// Abre el flujo de actualización de firmware de las gafas en Meta AI.
    func openFirmwareUpdate() {
        Task {
            do {
                try await wearables.openFirmwareUpdate()
            } catch {
                showError(error.localizedDescription)
            }
        }
    }

    func observeWiFiAwarePairingUpdates() async {
        await pairingViewModel.observePairingUpdates()
    }

    func showError(_ message: String) {
        DebugConsole.post("error: \(message)", "sdk", level: .error)
        errorMessage = message
        showError = true
    }

    func dismissError() {
        showError = false
    }
}
