import MWDATCore
import Observation

/// Emparejamiento pendiente por Wi-Fi Aware: el SDK nos da un "handle" con el código a mostrar.
struct PendingWiFiAwarePairing: Identifiable {
    let handle: WiFiAwarePairingHandle
    var id: DeviceIdentifier { handle.deviceIdentifier }
}

/// Escucha las peticiones de emparejamiento Wi-Fi Aware del SDK.
@Observable
@MainActor
final class WiFiAwarePairingViewModel {
    var pendingPairing: PendingWiFiAwarePairing?

    @ObservationIgnored private let pairingUpdates: AnyAsyncSequence<WiFiAwarePairingState>

    init(pairingUpdates: AnyAsyncSequence<WiFiAwarePairingState>) {
        self.pairingUpdates = pairingUpdates
    }

    func observePairingUpdates() async {
        for await state in pairingUpdates {
            switch state {
            case let .awaitingConfirmation(handle):
                pendingPairing = PendingWiFiAwarePairing(handle: handle)
            case .finished:
                pendingPairing = nil
            @unknown default:
                break
            }
        }
    }
}
