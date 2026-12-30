import SwiftUI

/// Sección Dispositivo: Device Center, Motion, Voz y Actividad.
struct DeviceScreen: View {
    let vm: CameraViewModel
    let deviceMonitor: DeviceMonitor
    let wearablesViewModel: WearablesViewModel

    private enum Destination: Hashable { case deviceCenter, capture, permissions, motion, voice, activity }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    link("Device Center", "eyeglasses", .deviceCenter)
                    link("Captura y grabación", "slider.horizontal.3", .capture)
                    link("Permisos", "checkmark.shield", .permissions)
                    link("Motion", "move.3d", .motion)
                    link("Voz", "waveform", .voice)
                    link("Actividad", "list.bullet.rectangle.portrait", .activity)
                }
                .listRowBackground(MaraColor.surface)
            }
            .scrollContentBackground(.hidden)
            .background(MaraColor.background.ignoresSafeArea())
            .tabBarInset()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Destination.self) { destination in
                switch destination {
                case .deviceCenter:
                    DeviceCenterSheet(monitor: deviceMonitor) { wearablesViewModel.openFirmwareUpdate() }
                case .permissions:
                    PermissionsView()
                        .tabBarInset()
                case .capture:
                    CaptureSettingsView(settings: vm.media.settings)
                case .motion:
                    MotionScreen(vm: vm)
                case .voice:
                    VoiceScreen(vm: vm)
                case .activity:
                    ActivityScreen(vm: vm, wearablesViewModel: wearablesViewModel)
                }
            }
        }
    }

    private func link(_ title: LocalizedStringKey, _ systemImage: String, _ destination: Destination) -> some View {
        NavigationLink(value: destination) {
            Label {
                Text(title).foregroundStyle(MaraColor.textPrimary)
            } icon: {
                Image(systemName: systemImage).foregroundStyle(MaraColor.accentText)
            }
        }
        .simultaneousGesture(TapGesture().onEnded { DebugConsole.tap("dispositivo: abrir \(destination)") })
    }
}
