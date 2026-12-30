import AVFoundation
import CoreBluetooth
import MWDATCore
import Photos
import Speech
import SwiftUI

/// Estado y solicitud de todos los permisos que usa la app, en un solo sitio.
@Observable
@MainActor
final class PermissionsViewModel {
    enum Kind: String, CaseIterable, Identifiable {
        case glassesCamera, glassesMicrophone, phoneMicrophone, speech, photos, bluetooth
        var id: String { rawValue }

        var title: String {
            switch self {
            case .glassesCamera: "Cámara de las gafas"
            case .glassesMicrophone: "Micrófono de las gafas"
            case .phoneMicrophone: "Micrófono (grabación)"
            case .speech: "Reconocimiento de voz"
            case .photos: "Guardar en Fotos"
            case .bluetooth: "Bluetooth"
            }
        }

        var detail: String {
            switch self {
            case .glassesCamera: "Vídeo y fotos. Se concede en Meta AI."
            case .glassesMicrophone: "Dictado y transcripción en directo. Se concede en Meta AI."
            case .phoneMicrophone: "Grabar audio con el micrófono de las gafas."
            case .speech: "Transcribir tus audios en el iPhone."
            case .photos: "Exportar fotos y vídeos al carrete."
            case .bluetooth: "Hablar con las gafas y reproducir audio."
            }
        }

        var icon: String {
            switch self {
            case .glassesCamera: "camera"
            case .glassesMicrophone: "mic"
            case .phoneMicrophone: "waveform"
            case .speech: "text.bubble"
            case .photos: "photo.on.rectangle"
            case .bluetooth: "dot.radiowaves.left.and.right"
            }
        }

        /// Sin estos la app no cumple su función principal.
        var isEssential: Bool { self == .glassesCamera || self == .bluetooth }
        var isManagedByMeta: Bool { self == .glassesCamera || self == .glassesMicrophone }
    }

    enum Status { case checking, granted, pending, denied }

    private(set) var statuses: [Kind: Status] = Dictionary(uniqueKeysWithValues: Kind.allCases.map { ($0, .checking) })
    private(set) var isRequestingAll = false
    private(set) var lastError: String?

    @ObservationIgnored private let wearables: WearablesInterface
    @ObservationIgnored private var bluetoothProbe: CBCentralManager?

    init(wearables: WearablesInterface) { self.wearables = wearables }

    func status(_ kind: Kind) -> Status { statuses[kind] ?? .checking }
    var grantedCount: Int { Kind.allCases.filter { status($0) == .granted }.count }
    var essentialsGranted: Bool { Kind.allCases.filter(\.isEssential).allSatisfy { status($0) == .granted } }
    var allGranted: Bool { grantedCount == Kind.allCases.count }

    // MARK: - Comprobar

    func refresh() async {
        for kind in Kind.allCases { statuses[kind] = await current(kind) }
    }

    private func current(_ kind: Kind) async -> Status {
        switch kind {
        case .glassesCamera: return await dat(.camera)
        case .glassesMicrophone: return await dat(.microphone)
        case .phoneMicrophone:
            switch AVAudioApplication.shared.recordPermission {
            case .granted: return .granted
            case .denied: return .denied
            default: return .pending
            }
        case .speech:
            switch SFSpeechRecognizer.authorizationStatus() {
            case .authorized: return .granted
            case .notDetermined: return .pending
            default: return .denied
            }
        case .photos:
            switch PHPhotoLibrary.authorizationStatus(for: .addOnly) {
            case .authorized, .limited: return .granted
            case .notDetermined: return .pending
            default: return .denied
            }
        case .bluetooth:
            switch CBManager.authorization {
            case .allowedAlways: return .granted
            case .notDetermined: return .pending
            default: return .denied
            }
        }
    }

    /// El SDK solo distingue concedido / no concedido: lo segundo se trata como «pendiente».
    private func dat(_ permission: Permission) async -> Status {
        do { return try await wearables.checkPermissionStatus(permission) == .granted ? .granted : .pending }
        catch { return .pending }
    }

    // MARK: - Solicitar

    func request(_ kind: Kind) async {
        lastError = nil
        DebugConsole.post("permisos: solicitando \(kind.title)", "permisos")
        switch kind {
        case .glassesCamera: await requestDat(.camera, kind)
        case .glassesMicrophone: await requestDat(.microphone, kind)
        case .phoneMicrophone: _ = await AVAudioApplication.requestRecordPermission()
        case .speech: await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { _ in c.resume() } }
        case .photos: _ = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        case .bluetooth:
            if bluetoothProbe == nil {
                bluetoothProbe = CBCentralManager(delegate: nil, queue: nil, options: [CBCentralManagerOptionShowPowerAlertKey: false])
            }
            try? await Task.sleep(for: .seconds(1))  // el aviso del sistema llega de forma asíncrona
        }
        statuses[kind] = await current(kind)
        DebugConsole.post("permisos: \(kind.title) → \(statuses[kind] == .granted ? "concedido" : "no concedido")", "permisos")
    }

    private func requestDat(_ permission: Permission, _ kind: Kind) async {
        do { _ = try await wearables.requestPermission(permission) }
        catch { lastError = "\(kind.title): \(error.localizedDescription)" }
    }

    /// Pide uno tras otro todos los pendientes.
    func requestAll() async {
        isRequestingAll = true
        for kind in Kind.allCases where status(kind) == .pending { await request(kind) }
        isRequestingAll = false
    }

    func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}
