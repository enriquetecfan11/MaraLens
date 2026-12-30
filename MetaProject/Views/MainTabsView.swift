import MWDATCore
import SwiftUI

/// Navegación con barra flotante y las cuatro secciones: Inicio, Visión IA, Biblioteca y Dispositivo. Un único `CameraViewModel` compartido.
struct MainTabsView: View {
    @State private var vm: CameraViewModel
    @State private var deviceMonitor: DeviceMonitor
    @State private var selection: AppTab = .home
    /// Vive aquí para que el análisis siga en curso aunque se cambie de sección.
    @State private var vision = VisionViewModel()
    let wearablesViewModel: WearablesViewModel

    init(wearables: WearablesInterface, wearablesViewModel: WearablesViewModel) {
        _vm = State(wrappedValue: CameraViewModel(wearables: wearables))
        _deviceMonitor = State(wrappedValue: DeviceMonitor(wearables: wearables))
        self.wearablesViewModel = wearablesViewModel
    }

    var body: some View {
        VStack(spacing: 0) {
            MaraHeader(vm: vm, wearablesViewModel: wearablesViewModel)
            Group {
            switch selection {
            case .home:
                CameraScreen(vm: vm, deviceMonitor: deviceMonitor, wearablesViewModel: wearablesViewModel)
            case .vision:
                VisionScreen(vision: vision, camera: vm)
            case .library:
                MediaLibraryScreen(media: vm.media, camera: vm)
            case .device:
                DeviceScreen(vm: vm, deviceMonitor: deviceMonitor, wearablesViewModel: wearablesViewModel)
            }
            }
            .transition(.opacity)
        }
        .overlay(alignment: .bottom) { MaraTabBar(selection: $selection) }
        .tint(MaraColor.accent)
        // Mantiene el Device Center sincronizado con los dispositivos que reporta el SDK.
        // Una foto de las gafas pedida desde Visión IA se entrega al análisis, no solo a la galería.
        .onChange(of: vm.photoCount) { if let photo = vm.photos.first { vision.receiveGlassesPhoto(photo) } }
        .onChange(of: vm.isCapturingPhoto) { _, capturing in
            // Si la captura termina sin foto (error), se deja de esperar.
            if !capturing, vision.isWaitingForGlasses { Task { try? await Task.sleep(for: .milliseconds(500)); vision.cancelGlassesCapture() } }
        }
        .onChange(of: wearablesViewModel.devices, initial: true) { _, ids in
            DebugConsole.post("dispositivos registrados: \(ids.count)", "sdk")
            deviceMonitor.sync(with: ids)
        }
        .onChange(of: selection) { old, new in DebugConsole.post("pestaña: \(old) → \(new)", "ui") }
        .onChange(of: deviceMonitor.primary?.state.batteryLevel) { _, level in
            DebugConsole.post("batería de las gafas: \(level.map { "\($0) %" } ?? "—")", "gafas")
        }
        .onChange(of: deviceMonitor.primary?.state.linkState.displayText) { _, text in
            DebugConsole.post("enlace de las gafas: \(text ?? "—")", "gafas")
        }
        .onChange(of: deviceMonitor.primary?.state.thermalLevel.displayText) { _, text in
            DebugConsole.post("temperatura de las gafas: \(text ?? "no disponible")", "gafas")
        }
        .overlay(alignment: .top) { errorBanner }
        .overlay(alignment: .bottom) { toast }
        .animation(.smooth, value: vm.showError)
        .animation(.smooth, value: vm.saveMessage)
        .confirmationDialog(
            "Se abrirá Meta AI para conceder el permiso de cámara.",
            isPresented: Binding(get: { vm.showPermissionRedirectConfirm }, set: { vm.showPermissionRedirectConfirm = $0 }),
            titleVisibility: .visible
        ) {
            Button("Continuar") { Task { await vm.confirmCameraPermissionRedirect() } }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog(
            "Se abrirá Meta AI para conceder el permiso de micrófono.",
            isPresented: Binding(get: { vm.showMicPermissionConfirm }, set: { vm.showMicPermissionConfirm = $0 }),
            titleVisibility: .visible
        ) {
            Button("Continuar") { Task { await vm.confirmMicPermission() } }
            Button("Cancelar", role: .cancel) {}
        }
    }

    // MARK: - Avisos globales

    @ViewBuilder
    private var errorBanner: some View {
        if vm.showError {
            ErrorBanner(message: vm.errorMessage) { vm.dismissError() }
                .padding(.horizontal, MaraSpace.l)
                .padding(.top, MaraSpace.xs)
                .transition(.move(edge: .top).combined(with: .opacity))
                .sensoryFeedback(.error, trigger: vm.errorMessage)
                // Se cierra solo pasados unos segundos.
                .task(id: vm.errorMessage) {
                    try? await Task.sleep(for: .seconds(6))
                    vm.dismissError()
                }
        }
    }

    @ViewBuilder
    private var toast: some View {
        if let message = vm.saveMessage {
            ToastPill(text: message)
                .padding(.bottom, 76)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .sensoryFeedback(.success, trigger: message)
                .task(id: message) {
                    try? await Task.sleep(for: .seconds(2))
                    vm.saveMessage = nil
                }
        }
    }
}
