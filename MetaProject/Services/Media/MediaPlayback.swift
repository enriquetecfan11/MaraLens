import AVFoundation
import AVKit
import SwiftUI

/// Reproducción de audio (y preparación de la sesión para vídeo). iOS decide la salida: con las gafas
/// emparejadas por Bluetooth el sistema las usa (A2DP); aquí se informa de la ruta real y se ofrece el
/// selector nativo para cambiarla. No se puede forzar la salida desde la app.
@Observable
@MainActor
final class MediaPlayback {
    private(set) var isPlaying = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var outputName = "iPhone"
    private(set) var outputIsBluetooth = false
    private(set) var lastError: String?

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var routeTask: Task<Void, Never>?

    init() {
        routeTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: AVAudioSession.routeChangeNotification) {
                self?.refreshRoute()
            }
        }
        refreshRoute()
    }

    deinit { routeTask?.cancel() }

    // MARK: - Audio

    func load(_ url: URL) async {
        stop()
        lastError = nil
        do {
            try await AudioSessionControl.activatePlayback()
            let p = try AVAudioPlayer(contentsOf: url)
            p.prepareToPlay()
            player = p
            duration = p.duration
            currentTime = 0
            refreshRoute()
        } catch {
            lastError = "No se pudo abrir el audio: \(error.localizedDescription)"
        }
    }

    func togglePlay() {
        guard let player else { return }
        if player.isPlaying { pause() } else { play() }
    }

    func play() {
        guard let player else { return }
        if player.currentTime >= player.duration - 0.05 { player.currentTime = 0 }
        guard player.play() else { lastError = "No se pudo iniciar la reproducción."; return }
        isPlaying = true
        refreshRoute()
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let p = self.player else { return }
                self.currentTime = p.currentTime
                if !p.isPlaying { self.isPlaying = false; return }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
        ticker?.cancel()
    }

    func seek(to time: Double) {
        guard let player else { return }
        player.currentTime = max(0, min(time, player.duration))
        currentTime = player.currentTime
    }

    func stop() {
        ticker?.cancel()
        player?.stop()
        player = nil
        isPlaying = false
        currentTime = 0
        duration = 0
    }

    // MARK: - Ruta

    func refreshRoute() {
        let out = AVAudioSession.sharedInstance().currentRoute.outputs.first
        switch out?.portType {
        case .some(.bluetoothA2DP), .some(.bluetoothHFP), .some(.bluetoothLE):
            outputName = out?.portName ?? "Bluetooth"; outputIsBluetooth = true
        case .some(.builtInSpeaker), .some(.builtInReceiver), .none:
            outputName = "iPhone"; outputIsBluetooth = false
        default:
            outputName = out?.portName ?? "Auriculares"; outputIsBluetooth = false
        }
    }

}

/// Selector de salida de audio nativo del sistema.
struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = UIColor(MaraColor.accentText)
        v.activeTintColor = UIColor(MaraColor.accent)
        v.prioritizesVideoDevices = false
        return v
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
