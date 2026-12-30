import Foundation
import MWDATCore
import Observation

/// Estado real de las gafas según el SDK (batería, enlace, carga, uso, patillas, térmico, compatibilidad).
/// Solo refleja lo que reporta `Device`: no hay datos simulados.
@Observable
@MainActor
final class DeviceMonitor {
    struct Entry: Identifiable, Equatable {
        let id: DeviceIdentifier
        var name: String
        var type: DeviceType
        var state: DeviceState
    }

    private(set) var entries: [Entry] = []

    /// Las gafas conectadas, o en su defecto las primeras registradas.
    var primary: Entry? {
        entries.first(where: { $0.state.linkState == .connected }) ?? entries.first
    }

    @ObservationIgnored private let wearables: WearablesInterface
    @ObservationIgnored private var tokens: [DeviceIdentifier: AnyListenerToken] = [:]

    init(wearables: WearablesInterface) {
        self.wearables = wearables
    }

    /// Sincroniza los dispositivos observados con la lista actual del SDK.
    func sync(with identifiers: [DeviceIdentifier]) {
        tokens = tokens.filter { identifiers.contains($0.key) }
        entries.removeAll { !identifiers.contains($0.id) }

        for id in identifiers {
            guard let device = wearables.deviceForIdentifier(id) else { continue }
            let snapshot = DeviceState(
                linkState: device.linkState,
                compatibility: device.compatibility(),
                batteryLevel: device.batteryLevel,
                chargingState: device.chargingState,
                donState: device.donState,
                hingeState: device.hingeState,
                thermalLevel: device.thermalLevel
            )
            if let index = entries.firstIndex(where: { $0.id == id }) {
                entries[index].state = snapshot
            } else {
                entries.append(Entry(id: id, name: device.nameOrId(), type: device.deviceType(), state: snapshot))
            }
            guard tokens[id] == nil else { continue }
            // El SDK avisa de cada cambio de estado; lo reflejamos en el hilo principal.
            tokens[id] = device.addDeviceStateListener { [weak self] state in
                Task { @MainActor [weak self] in self?.update(id, state) }
            }
        }
    }

    private func update(_ id: DeviceIdentifier, _ state: DeviceState) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].state = state
    }
}
